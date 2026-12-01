import Foundation
import Observation

/// The notes folder, its contents and the notes that are open.
@MainActor
@Observable
public final class NoteStore {
    public enum State: Equatable {
        case loading
        case ready(URL)
        case missingFolder(URL)
        case needsLocalFolder(URL)
        case failed(String)
    }

    public static let folderDefaultsKey = "notesFolderPath"
    static let selectionDefaultsKey = "lastSelectedNote"

    public private(set) var state: State = .loading
    public private(set) var notes: [Note] = []
    public private(set) var selectedDocument: NoteDocument?
    /// A failed user action, until dismissed.
    public var errorMessage: String?

    public var selection: Note.ID? {
        didSet {
            guard selection != oldValue else { return }
            selectedDocument?.save()
            if let selection { defaults.set(selection, forKey: Self.selectionDefaultsKey) }
            showSelectedDocument()
        }
    }

    /// Open notes by file path. A document with unsaved changes stays here,
    /// even after a change of folder, until it has been saved.
    @ObservationIgnored private var documents: [String: NoteDocument] = [:]
    private let locator: FolderLocator
    private let defaults: UserDefaults
    private let saveSchedule: SaveSchedule

    public init(
        locator: FolderLocator = FolderLocator(),
        defaults: UserDefaults = .standard,
        saveSchedule: SaveSchedule = SaveSchedule()
    ) {
        self.locator = locator
        self.defaults = defaults
        self.saveSchedule = saveSchedule
    }

    /// Finds the notes folder and lists it.
    public func open() {
        let savedPath = defaults.string(forKey: Self.folderDefaultsKey)
        do {
            switch try locator.resolve(savedPath: savedPath) {
            case .ready(let url):
                // Only remember a newly picked default. A path supplied as a
                // launch argument must not overwrite the stored preference.
                if savedPath == nil { remember(url) }
                load(url)
            case .missing(let url):
                clear(.missingFolder(url))
            case .needsLocalFolder(let url):
                clear(.needsLocalFolder(url))
            }
        } catch {
            clear(.failed(error.localizedDescription))
        }
    }

    /// Switches to a folder the user picked.
    public func choose(folder: URL) {
        saveAll()
        selection = nil
        discardDocuments { _ in true }
        remember(folder)
        load(folder)
    }

    /// Creates and uses the local fallback folder, after the user agrees.
    public func useLocalFolder() {
        do {
            try FileManager.default.createDirectory(
                at: locator.localFolder,
                withIntermediateDirectories: true
            )
            choose(folder: locator.localFolder)
        } catch {
            clear(.failed(error.localizedDescription))
        }
    }

    /// Saves, then re-reads the current folder, or retries finding it.
    public func refresh() {
        saveAll()
        if case .ready(let url) = state {
            load(url)
        } else {
            open()
        }
    }

    /// Creates the next "Untitled" note and selects it.
    @discardableResult
    public func newNote() -> NoteDocument? {
        guard case .ready(let folder) = state else { return nil }
        do {
            var number = Self.nextUntitledNumber(after: try NoteFolder.notes(in: folder))
            var url: URL
            while true {
                url = folder.appending(path: "Untitled \(number).txt")
                do {
                    try NoteFile.create(url, containing: Data())
                    break
                } catch CocoaError.fileWriteFileExists {
                    number += 1
                }
            }
            notes = try NoteFolder.notes(in: folder)
            selection = url.lastPathComponent
            return selectedDocument
        } catch {
            errorMessage = "Could not create a note. \(error.localizedDescription)"
            return nil
        }
    }

    /// Saves every note with unsaved changes. Returns false if any remain.
    @discardableResult
    public func saveAll() -> Bool {
        var allSaved = true
        for document in Array(documents.values) where document.isDirty {
            if !document.save() { allSaved = false }
        }
        return allSaved
    }

    public var unsavedFilenames: [String] {
        documents.values.filter(\.isDirty).map(\.url.lastPathComponent).sorted()
    }

    static func nextUntitledNumber(after notes: [Note]) -> Int {
        let numbers = notes.compactMap { note -> Int? in
            let title = Note.title(forFilename: note.id)
            guard let match = title.wholeMatch(of: /(?i)untitled (\d{1,9})/) else { return nil }
            return Int(match.1)
        }
        return (numbers.max() ?? 0) + 1
    }

    private func load(_ folder: URL) {
        guard FolderLocator.isDirectory(folder) else {
            clear(.missingFolder(folder))
            return
        }
        do {
            notes = try NoteFolder.notes(in: folder)
        } catch {
            clear(.failed(error.localizedDescription))
            return
        }
        state = .ready(folder)
        discardDocuments { !FileManager.default.fileExists(atPath: $0.url.path(percentEncoded: false)) }

        let names = Set(notes.map(\.id))
        if let selection, names.contains(selection) {
            showSelectedDocument()
        } else if let last = defaults.string(forKey: Self.selectionDefaultsKey),
                  selection == nil, names.contains(last) {
            selection = last
        } else {
            selection = nil
        }
    }

    /// Re-lists the folder without touching open notes.
    private func relist() {
        guard case .ready(let folder) = state,
              let notes = try? NoteFolder.notes(in: folder)
        else { return }
        self.notes = notes
    }

    private func showSelectedDocument() {
        guard case .ready(let folder) = state, let selection else {
            selectedDocument = nil
            return
        }
        let url = folder.appending(path: selection)
        let key = url.standardizedFileURL.path(percentEncoded: false)
        if let document = documents[key] {
            document.reloadIfClean()
            selectedDocument = document
        } else {
            let document = NoteDocument(
                url: url,
                schedule: saveSchedule,
                didCreateFile: { [weak self] in self?.relist() }
            )
            documents[key] = document
            selectedDocument = document
        }
    }

    /// Drops matching documents that have nothing left to save.
    private func discardDocuments(where shouldDiscard: (NoteDocument) -> Bool) {
        for (key, document) in documents where !document.isDirty && shouldDiscard(document) {
            document.discard()
            documents[key] = nil
        }
    }

    private func clear(_ newState: State) {
        notes = []
        selectedDocument?.save()
        state = newState
        selection = nil
        selectedDocument = nil
        discardDocuments { _ in true }
    }

    private func remember(_ folder: URL) {
        defaults.set(folder.path(percentEncoded: false), forKey: Self.folderDefaultsKey)
    }
}
