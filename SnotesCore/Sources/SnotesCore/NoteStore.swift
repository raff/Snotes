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
            if let selection { defaults.set(selection, forKey: Self.selectionDefaultsKey) }
            // The same note under a new name needs nothing else.
            guard !isFollowingRename else { return }
            selectedDocument?.save()
            showSelectedDocument()
        }
    }

    /// Open notes by file path. A document with unsaved changes stays here,
    /// even after a change of folder, until it has been saved.
    @ObservationIgnored private var documents: [String: NoteDocument] = [:]
    @ObservationIgnored private var isFollowingRename = false
    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored private var watchedFolder: URL?
    /// Paths reported as changed since the last sync.
    @ObservationIgnored private var changedPaths: Set<String> = []
    @ObservationIgnored private(set) var scheduledSync: Task<Void, Never>?
    @ObservationIgnored private(set) var conflictCheck: Task<Void, Never>?
    private let locator: FolderLocator
    private let defaults: UserDefaults
    private let saveSchedule: SaveSchedule
    private let trash: (URL) throws -> Void
    private let watchesFolder: Bool
    private let fileSystem: FileSystem
    private let resolver: ConflictResolver

    /// - Parameter watchesFolder: follow changes to the folder as they happen.
    public convenience init(
        locator: FolderLocator = FolderLocator(),
        defaults: UserDefaults = .standard,
        saveSchedule: SaveSchedule = SaveSchedule(),
        watchesFolder: Bool = false,
        trash: @escaping (URL) throws -> Void = {
            try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
        }
    ) {
        self.init(
            locator: locator,
            defaults: defaults,
            saveSchedule: saveSchedule,
            watchesFolder: watchesFolder,
            fileSystem: .live,
            resolver: ConflictResolver(),
            trash: trash
        )
    }

    init(
        locator: FolderLocator,
        defaults: UserDefaults,
        saveSchedule: SaveSchedule = SaveSchedule(),
        watchesFolder: Bool = false,
        fileSystem: FileSystem = .live,
        resolver: ConflictResolver = ConflictResolver(),
        trash: @escaping (URL) throws -> Void = { _ in }
    ) {
        self.locator = locator
        self.defaults = defaults
        self.saveSchedule = saveSchedule
        self.watchesFolder = watchesFolder
        self.fileSystem = fileSystem
        self.resolver = resolver
        self.trash = trash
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
        guard case .ready(let folder) = state else {
            saveAll()
            open()
            return
        }
        syncWithDisk()
        saveAll()
        checkForConflicts(in: notes.map(\.url), folder: folder)
    }

    /// Takes in changes made to the folder by iCloud or other programs:
    /// renames, new and deleted files, new contents and conflicts.
    func syncWithDisk() {
        guard case .ready(let folder) = state else { return }
        guard FolderLocator.isDirectory(folder),
              let names = try? FileManager.default.contentsOfDirectory(
                  atPath: folder.path(percentEncoded: false))
        else {
            load(folder)
            return
        }
        // Renames first, so that saving does not bring back an old name.
        for document in Array(documents.values) where isInFolder(document, folder) {
            document.followRename(among: names)
        }
        for document in Array(documents.values) {
            // Other clean notes are re-read when next selected.
            if document.isDirty || document === selectedDocument {
                document.syncWithDisk()
            }
        }
        guard let listed = try? NoteFolder.notes(in: folder) else {
            load(folder)
            return
        }
        if notes != listed { notes = listed }
        discardDocuments { fileSystem.status($0.url) == nil }

        if let selection, !notes.contains(where: { $0.id == selection }) {
            self.selection = nil
        } else if selectedDocument?.isDiscarded ?? (selection != nil) {
            showSelectedDocument()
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

    /// Renames a note's file to match `title`. Returns false if nothing was
    /// renamed.
    @discardableResult
    public func rename(_ id: Note.ID, to title: String) -> Bool {
        guard case .ready(let folder) = state,
              let note = notes.first(where: { $0.id == id }),
              title != note.title,
              let wanted = NoteName.filename(forTitle: title, replacing: id),
              wanted != id
        else { return false }

        let source = folder.appending(path: id)
        let document = documents[key(source)]
        if let document, !document.save() {
            errorMessage = "“\(note.title)” was not renamed because it could not be saved."
            return false
        }
        do {
            let entries = try FileManager.default.contentsOfDirectory(
                atPath: folder.path(percentEncoded: false)
            )
            // Names still owed to unsaved notes are taken too.
            let unsaved = documents.values
                .filter { $0.isDirty && $0.url.deletingLastPathComponent().path == folder.path }
                .map(\.url.lastPathComponent)
            let filename = NoteName.unused(wanted, among: (entries + unsaved).filter { $0 != id })
            guard filename != id else { return false }

            let destination = folder.appending(path: filename)
            try NoteFile.move(source, to: destination)

            if let document {
                documents[key(source)] = nil
                documents[key(destination)]?.discard()
                documents[key(destination)] = document
                document.didMove(to: destination)
            }
            notes = try NoteFolder.notes(in: folder)
            if selection == id { selection = filename }
            return true
        } catch {
            errorMessage = "Could not rename “\(note.title)”. \(error.localizedDescription)"
            return false
        }
    }

    /// Moves a note's file to the Trash, saving any unsaved text into it first.
    public func moveToTrash(_ id: Note.ID) {
        guard case .ready(let folder) = state,
              let index = notes.firstIndex(where: { $0.id == id })
        else { return }
        let title = notes[index].title
        let url = folder.appending(path: id)
        let document = documents[key(url)]
        if let document, !document.save() {
            errorMessage = "“\(title)” was not deleted because it could not be saved."
            return
        }
        do {
            // Already gone is as good as deleted.
            if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
                try NoteFile.remove(url, using: trash)
            }
            document?.discard()
            documents[key(url)] = nil

            let wasSelected = selection == id
            notes = try NoteFolder.notes(in: folder)
            if wasSelected {
                // The note that took its place, or the new last one.
                selection = notes.isEmpty ? nil : notes[min(index, notes.count - 1)].id
            }
        } catch {
            errorMessage = "Could not move “\(title)” to the Trash. \(error.localizedDescription)"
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

    /// The edited text of notes in the current folder that is not yet on disk.
    var unsavedTexts: [Note.ID: String] {
        guard case .ready(let folder) = state else { return [:] }
        var texts: [Note.ID: String] = [:]
        for document in documents.values where document.isDirty {
            let name = document.url.lastPathComponent
            if key(folder.appending(path: name)) == key(document.url) {
                texts[name] = document.text
            }
        }
        return texts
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
        watch(folder)
        discardDocuments { fileSystem.status($0.url) == nil }

        let names = Set(notes.map(\.id))
        if let selection, names.contains(selection) {
            showSelectedDocument()
        } else if let last = defaults.string(forKey: Self.selectionDefaultsKey),
                  selection == nil, names.contains(last) {
            selection = last
        } else {
            selection = nil
        }
        checkForConflicts(in: notes.map(\.url), folder: folder)
    }

    private func watch(_ folder: URL) {
        guard watchesFolder, watchedFolder != folder else { return }
        watcher?.stop()
        watchedFolder = folder
        changedPaths = []
        watcher = FolderWatcher(folder: folder) { [weak self] url in
            let path = url.path(percentEncoded: false)
            Task { @MainActor in self?.folderChanged(path) }
        }
    }

    func stopWatching() {
        watcher?.stop()
        watcher = nil
        watchedFolder = nil
        scheduledSync?.cancel()
        scheduledSync = nil
    }

    /// Collects a burst of change reports into one sync.
    private func folderChanged(_ path: String) {
        changedPaths.insert(path)
        guard scheduledSync == nil else { return }
        scheduledSync = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            self?.syncAfterChanges()
        }
    }

    private func syncAfterChanges() {
        scheduledSync = nil
        let names = Set(changedPaths.map { URL(filePath: $0).lastPathComponent })
        changedPaths = []
        // A folder that was missing may be back.
        guard case .ready(let folder) = state else {
            open()
            return
        }
        syncWithDisk()
        checkForConflicts(
            in: notes.filter { names.contains($0.id) }.map(\.url),
            folder: folder
        )
    }

    /// Saves any iCloud conflict versions of these files as notes.
    private func checkForConflicts(in urls: [URL], folder: URL) {
        guard !urls.isEmpty else { return }
        let previous = conflictCheck
        conflictCheck = Task { [weak self, resolver] in
            await previous?.value
            let copies = await resolver.resolve(urls)
            if !copies.isEmpty { self?.report(copies) }
        }
    }

    private func report(_ copies: [ConflictResolver.Copy]) {
        for copy in copies {
            documents[key(copy.original)]?.conflict = NoteDocument.ConflictNotice(
                copyName: copy.copy.lastPathComponent,
                origin: .iCloud
            )
        }
        relist()
    }

    private func documentMoved(_ document: NoteDocument, from old: URL) {
        let oldKey = key(old), newKey = key(document.url)
        if let other = documents[newKey], other !== document {
            if other.save() {
                other.discard()
            } else {
                // Keep trying to save it; its text must not be dropped.
                documents[newKey + "\u{0}\(UUID().uuidString)"] = other
            }
        }
        documents[oldKey] = nil
        documents[newKey] = document
        relist()
        if selectedDocument === document {
            isFollowingRename = true
            selection = document.url.lastPathComponent
            isFollowingRename = false
        }
    }

    private func isInFolder(_ document: NoteDocument, _ folder: URL) -> Bool {
        key(document.url.deletingLastPathComponent()) == key(folder)
    }

    /// Re-lists the folder without touching open notes.
    private func relist() {
        guard case .ready(let folder) = state,
              let listed = try? NoteFolder.notes(in: folder)
        else { return }
        if notes != listed { notes = listed }
    }

    private func showSelectedDocument() {
        guard case .ready(let folder) = state, let selection else {
            selectedDocument = nil
            return
        }
        let url = folder.appending(path: selection)
        let key = key(url)
        if let document = documents[key] {
            document.reloadIfClean()
            selectedDocument = document
        } else {
            let document = NoteDocument(
                url: url,
                schedule: saveSchedule,
                fileSystem: fileSystem,
                didCreateFile: { [weak self] in self?.relist() },
                didFollowRename: { [weak self] in self?.documentMoved($0, from: $1) }
            )
            documents[key] = document
            selectedDocument = document
        }
    }

    private func key(_ url: URL) -> String {
        url.standardizedFileURL.path(percentEncoded: false)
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
