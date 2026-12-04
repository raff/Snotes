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
    public static let sortDefaultsKey = "noteSort"

    public private(set) var state: State = .loading
    /// Favorites first, then the rest in the chosen order.
    public private(set) var notes: [Note] = []
    /// How the notes after the favorites are ordered.
    public var sort = NoteSort.title {
        didSet {
            guard sort != oldValue else { return }
            defaults.set(sort.rawValue, forKey: Self.sortDefaultsKey)
            show(listing)
        }
    }
    /// Favorite filenames in order, including any whose file is not here.
    public private(set) var favorites: [Note.ID] = []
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
    /// The folder's notes by title.
    @ObservationIgnored private var listing: [Note] = []
    /// The favorites file as last read.
    @ObservationIgnored private var favoritesStatus: FileStatus?
    /// Which file each favorite is, to recognise it after a rename.
    @ObservationIgnored private var favoriteFiles: [Note.ID: FileStatus] = [:]
    /// Changes waiting for the favorites file to arrive from iCloud.
    @ObservationIgnored private var pendingFavoriteChanges: [(inout [String]) -> Void] = []
    @ObservationIgnored private(set) var favoritesDownload: Task<Void, Never>?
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
        sort = defaults.string(forKey: Self.sortDefaultsKey).flatMap(NoteSort.init) ?? .title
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
        mergeFavoriteConflicts(in: folder)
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
        loadFavorites(in: folder)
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
        show(listed)
        followFavoriteRenames()
        discardDocuments { fileSystem.status($0.url) == nil }

        if let selection, !notes.contains(where: { $0.id == selection }) {
            self.selection = nil
        } else if selectedDocument?.isDiscarded ?? (selection != nil) {
            showSelectedDocument()
        }
    }

    /// Creates the next "Untitled" note and selects it.
    @discardableResult
    public func newNote(format: NoteFormat = .plainText, contents: Data = Data()) -> NoteDocument? {
        guard case .ready(let folder) = state else { return nil }
        do {
            var number = Self.nextUntitledNumber(after: try NoteFolder.notes(in: folder))
            var url: URL
            while true {
                url = folder.appending(path: "Untitled \(number).\(format.fileExtension)")
                do {
                    try NoteFile.create(url, containing: contents)
                    break
                } catch CocoaError.fileWriteFileExists {
                    number += 1
                }
            }
            // A new note is not the favorite that once had its name.
            renameFavorite(nil, to: url.lastPathComponent)
            show(try NoteFolder.notes(in: folder))
            selection = url.lastPathComponent
            return selectedDocument
        } catch {
            errorMessage = "Could not create a note. \(error.localizedDescription)"
            return nil
        }
    }

    /// Creates a note called `title`, or a numbered variant of it if taken, and
    /// selects it.
    /// - Parameter old: the filename whose extension a title without one takes.
    @discardableResult
    public func newNote(titled title: String, like old: String, contents: Data) -> NoteDocument? {
        guard case .ready(let folder) = state,
              let wanted = NoteName.filename(forTitle: title, replacing: old)
        else { return nil }
        do {
            let others = try NoteFolder.notes(in: folder).map(\.id)
            let url = folder.appending(path: NoteName.unused(wanted, among: others))
            try NoteFile.create(url, containing: contents)
            renameFavorite(nil, to: url.lastPathComponent)
            show(try NoteFolder.notes(in: folder))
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
            renameFavorite(id, to: filename)
            show(try NoteFolder.notes(in: folder))
            if selection == id { selection = filename }
            return true
        } catch {
            errorMessage = "Could not rename “\(note.title)”. \(error.localizedDescription)"
            return false
        }
    }

    /// Why a file cannot become a note, or nil if it can: it must be text (RTF
    /// for an `.rtf` file) and not too large. Cheap to ask before offering to
    /// import it.
    public func importProblem(with source: URL) -> String? {
        let name = source.lastPathComponent
        do {
            let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= NoteDocument.sizeLimit else { return "“\(name)” is too large to be a note." }
            let data = try NoteFile.read(source)
            let isRich = NoteFormat(fileExtension: source.pathExtension) == .richText
            let isText = isRich ? RichText.plainText(from: data) != nil : TextFileFormat.decode(data) != nil
            return isText ? nil : "“\(name)” is not a text file."
        } catch {
            return "Could not read “\(name)”. \(error.localizedDescription)"
        }
    }

    /// Brings a text file from outside the notes folder in as a note, by
    /// copying it or moving it to the folder (the original goes to the Trash).
    /// A file already in the folder is just selected. Anything that is not
    /// text, or is too large, is refused with a message.
    public func importNote(from source: URL, moving: Bool) {
        guard case .ready(let folder) = state else { return }
        let name = source.lastPathComponent
        if key(source.deletingLastPathComponent()) == key(folder) {
            if notes.contains(where: { $0.id == name }) { selection = name }
            return
        }
        do {
            if let problem = importProblem(with: source) {
                errorMessage = problem
                return
            }
            let data = try NoteFile.read(source)
            let entries = try FileManager.default.contentsOfDirectory(
                atPath: folder.path(percentEncoded: false)
            )
            // A leading dot would hide the note; odd characters are replaced.
            let wanted = NoteName.filename(forTitle: name, replacing: name) ?? "Imported.txt"
            let filename = NoteName.unused(wanted, among: entries)
            try NoteFile.create(folder.appending(path: filename), containing: data)
            if moving { try NoteFile.remove(source, using: trash) }
            show(try NoteFolder.notes(in: folder))
            selection = filename
        } catch {
            errorMessage = "Could not import “\(name)”. \(error.localizedDescription)"
        }
    }

    /// Copies a note's file to `destination`, replacing what is there, after
    /// saving any unsaved text into it. The note stays where it is. A
    /// destination in the notes folder is refused: it could overwrite a note.
    public func exportNote(_ id: Note.ID, to destination: URL) {
        guard case .ready(let folder) = state,
              let note = notes.first(where: { $0.id == id })
        else { return }
        // Links resolved, so that another path to the folder is still the folder.
        let parent = { (url: URL) in self.key(url.resolvingSymlinksInPath()) }
        if parent(destination.deletingLastPathComponent()) == parent(folder) {
            errorMessage = "Choose a place outside the notes folder to export to."
            return
        }
        let url = folder.appending(path: id)
        if let document = documents[key(url)], !document.save() {
            errorMessage = "“\(note.title)” was not exported because it could not be saved."
            return
        }
        do {
            try NoteFile.read(url).write(to: destination, options: .atomic)
        } catch {
            errorMessage = "Could not export “\(note.title)”. \(error.localizedDescription)"
        }
    }

    /// Makes a note of another format from `contents` and moves the original to
    /// the Trash, keeping its place among the favorites. Selects the new note.
    @discardableResult
    public func convert(_ id: Note.ID, to format: NoteFormat, contents: Data) -> Bool {
        guard case .ready(let folder) = state,
              let note = notes.first(where: { $0.id == id }),
              note.format != format
        else { return false }
        if let document = documents[key(folder.appending(path: id))], !document.save() {
            errorMessage = "“\(note.title)” was not converted because it could not be saved."
            return false
        }
        do {
            let entries = try FileManager.default.contentsOfDirectory(
                atPath: folder.path(percentEncoded: false)
            )
            let filename = NoteName.unused(
                note.title + "." + format.fileExtension,
                among: entries.filter { $0 != id }
            )
            try NoteFile.create(folder.appending(path: filename), containing: contents)
            // The new note takes the old one's star and place, so that the old
            // one can go without unmarking anything.
            renameFavorite(id, to: filename)
            moveToTrash(id)
            show(try NoteFolder.notes(in: folder))
            selection = filename
            return true
        } catch {
            errorMessage = "Could not convert “\(note.title)”. \(error.localizedDescription)"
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
            if isFavorite(id) { setFavorite(id, false) }
            show(try NoteFolder.notes(in: folder))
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
        let listed: [Note]
        do {
            listed = try NoteFolder.notes(in: folder)
        } catch {
            clear(.failed(error.localizedDescription))
            return
        }
        if state != .ready(folder) { forgetFavorites() }
        state = .ready(folder)
        loadFavorites(in: folder)
        show(listed)
        followFavoriteRenames()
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
        mergeFavoriteConflicts(in: folder)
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
        if names.contains(FavoritesFile.name) { mergeFavoriteConflicts(in: folder) }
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
        if case .ready(let folder) = state, isInFolder(document, folder),
           isFavorite(old.lastPathComponent) {
            renameFavorite(old.lastPathComponent, to: document.url.lastPathComponent)
        }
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
        show(listed)
    }

    /// Updates the list of notes, putting favorites first.
    private func show(_ listed: [Note]) {
        listing = listed
        let byID = Dictionary(listed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let first = favorites.compactMap { byID[$0] }
        let rest = listed.filter { !favorites.contains($0.id) }
        // The listing is already in title order.
        let arranged = first + (sort == .title ? rest : rest.sorted(by: sort.areInOrder))
        if notes != arranged { notes = arranged }
        for note in first {
            if let status = fileSystem.status(note.url) { favoriteFiles[note.id] = status }
        }
    }

    private func setFavorites(_ new: [Note.ID]) {
        guard favorites != new else { return }
        favorites = new
        show(listing)
    }

    private func forgetFavorites() {
        favoritesDownload?.cancel()
        favoritesDownload = nil
        pendingFavoriteChanges = []
        favoritesStatus = nil
        favoriteFiles = [:]
        favorites = []
        listing = []
    }

    /// Reads the favorites file. One that cannot be read leaves things as they
    /// are; one that is only in iCloud is fetched in the background.
    private func loadFavorites(in folder: URL) {
        let url = FavoritesFile.url(in: folder)
        guard let status = fileSystem.status(url) else {
            favoritesStatus = nil
            setFavorites([])
            return
        }
        guard status.isDownloaded else {
            if !(favoritesStatus.map(status.hasSameContents) ?? false) {
                downloadFavorites(in: folder)
            }
            return
        }
        guard let data = try? NoteFile.read(url),
              let read = try? FavoritesFile.decode(data)
        else { return }
        favoritesStatus = status
        setFavorites(read)
        applyPendingFavoriteChanges()
    }

    /// Applies a change to the favorites, now or once their file has arrived.
    func changeFavorites(_ change: @escaping (inout [String]) -> Void) {
        guard case .ready(let folder) = state else { return }
        let url = FavoritesFile.url(in: folder)
        if fileSystem.status(url)?.isDownloaded == false {
            pendingFavoriteChanges.append(change)
            downloadFavorites(in: folder)
            return
        }
        do {
            let new = try FavoritesFile.update(in: folder, change)
            favoritesStatus = fileSystem.status(url)
            setFavorites(new)
        } catch {
            errorMessage = "Could not save the favorites. \(error.localizedDescription)"
        }
    }

    private func downloadFavorites(in folder: URL) {
        guard favoritesDownload == nil else { return }
        let url = FavoritesFile.url(in: folder)
        favoritesDownload = Task { [weak self, fileSystem] in
            let result: Result<Data, any Error>
            do {
                result = .success(try await fileSystem.download(url))
            } catch {
                result = .failure(error)
            }
            guard let self, !Task.isCancelled else { return }
            self.favoritesDownload = nil
            switch result {
            case .success(let data):
                guard let read = try? FavoritesFile.decode(data) else { return }
                self.favoritesStatus = fileSystem.status(url)
                self.setFavorites(read)
                self.applyPendingFavoriteChanges()
            case .failure(let error):
                // Waiting changes are tried again with the next download. With
                // none, there is nothing the user needs to be told.
                if !self.pendingFavoriteChanges.isEmpty {
                    self.errorMessage =
                        "Could not download the favorites. \(error.localizedDescription)"
                }
            }
        }
    }

    private func applyPendingFavoriteChanges() {
        let changes = pendingFavoriteChanges
        pendingFavoriteChanges = []
        // If the file has been evicted again, they wait once more.
        for change in changes { changeFavorites(change) }
    }

    /// Finds favorites that were renamed elsewhere.
    private func followFavoriteRenames() {
        let names = Set(listing.map(\.id))
        for old in favorites where !names.contains(old) {
            guard let known = favoriteFiles[old],
                  let renamed = listing.first(where: {
                      fileSystem.status($0.url)?.isSameFile(as: known) ?? false
                  })
            else { continue }
            favoriteFiles[old] = nil
            renameFavorite(old, to: renamed.id)
        }
    }

    /// Combines versions of the favorites that iCloud could not reconcile.
    private func mergeFavoriteConflicts(in folder: URL) {
        let previous = conflictCheck
        conflictCheck = Task { [weak self, resolver] in
            await previous?.value
            if await resolver.mergeFavorites(in: folder) {
                guard let self, self.state == .ready(folder) else { return }
                self.loadFavorites(in: folder)
            }
        }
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
        forgetFavorites()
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
