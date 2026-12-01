import Foundation
import Testing
@testable import SnotesCore

@MainActor
struct FavoritesTests {
    private let home: TemporaryDirectory
    private let folder: URL
    private let defaults: UserDefaults

    init() throws {
        home = try TemporaryDirectory()
        folder = try home.directory("notes")
        let suite = home.url.appending(path: "defaults").path(percentEncoded: false)
        defaults = try #require(UserDefaults(suiteName: suite))
    }

    private func makeStore(
        notes: [String] = ["a.txt", "b.txt", "c.txt", "d.txt"],
        fileSystem: FileSystem = .live,
        resolver: ConflictResolver = ConflictResolver()
    ) throws -> NoteStore {
        for name in notes { try home.file("notes/\(name)", name) }
        let store = NoteStore(
            locator: FolderLocator(homeDirectory: home.url),
            defaults: defaults,
            fileSystem: fileSystem,
            resolver: resolver
        )
        store.choose(folder: folder)
        return store
    }

    private var file: URL { FavoritesFile.url(in: folder) }
    private func saved() throws -> [String] {
        try FavoritesFile.decode(Data(contentsOf: file))
    }
    private func save(_ favorites: [String]) throws {
        try FavoritesFile.encode(favorites).write(to: file, options: .atomic)
    }
    private func names(_ store: NoteStore) -> [String] { store.notes.map(\.id) }
    private func move(_ from: String, _ to: String) throws {
        try FileManager.default.moveItem(
            at: folder.appending(path: from),
            to: folder.appending(path: to)
        )
    }

    @Test func nothingIsWrittenUntilThereIsAFavorite() throws {
        let store = try makeStore()

        store.setFavorite("a.txt", false)

        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
    }

    @Test func favoritesLeadTheListInTheOrderAdded() throws {
        let store = try makeStore()

        store.setFavorite("c.txt", true)
        store.setFavorite("b.txt", true)
        store.setFavorite("c.txt", true)

        #expect(names(store) == ["c.txt", "b.txt", "a.txt", "d.txt"])
        #expect(store.favoriteNotes.map(\.id) == ["c.txt", "b.txt"])
        #expect(try saved() == ["c.txt", "b.txt"])

        store.setFavorite("c.txt", false)
        #expect(names(store) == ["b.txt", "a.txt", "c.txt", "d.txt"])
    }

    @Test func theFavoritesFileIsNotANote() throws {
        let store = try makeStore()
        store.setFavorite("a.txt", true)
        store.syncWithDisk()

        #expect(store.notes.count == 4)
    }

    @Test func favoritesAreReadBack() throws {
        try save(["d.txt", "b.txt"])

        let store = try makeStore()

        #expect(names(store) == ["d.txt", "b.txt", "a.txt", "c.txt"])
    }

    @Test func changesMadeElsewhereAppear() throws {
        let store = try makeStore()
        store.setFavorite("a.txt", true)

        try save(["d.txt"])
        store.syncWithDisk()

        #expect(names(store) == ["d.txt", "a.txt", "b.txt", "c.txt"])
    }

    @Test func aChangeKeepsWhatWasSavedElsewhere() throws {
        let store = try makeStore()
        try save(["d.txt"])

        store.setFavorite("b.txt", true)

        #expect(try saved() == ["d.txt", "b.txt"])
        #expect(store.favorites == ["d.txt", "b.txt"])
    }

    @Test func favoritesMoveUpAndDown() throws {
        let store = try makeStore()
        for name in ["a.txt", "b.txt", "c.txt"] { store.setFavorite(name, true) }

        store.moveFavorite("c.txt", by: -1)
        #expect(try saved() == ["a.txt", "c.txt", "b.txt"])
        store.moveFavorite("a.txt", by: 1)
        #expect(try saved() == ["c.txt", "a.txt", "b.txt"])
        store.moveFavorite("a.txt", by: 1)
        #expect(try saved() == ["c.txt", "b.txt", "a.txt"])

        #expect(!store.canMoveFavorite("c.txt", by: -1))
        #expect(!store.canMoveFavorite("a.txt", by: 1))
        #expect(!store.canMoveFavorite("d.txt", by: -1))
        store.moveFavorite("c.txt", by: -1)
        #expect(try saved() == ["c.txt", "b.txt", "a.txt"])
    }

    @Test func movingSkipsFavoritesThatAreNotHere() throws {
        try save(["a.txt", "gone.txt", "b.txt"])
        let store = try makeStore()

        store.moveFavorite("b.txt", by: -1)

        #expect(store.favoriteNotes.map(\.id) == ["b.txt", "a.txt"])
        #expect(try saved() == ["b.txt", "a.txt", "gone.txt"])
    }

    @Test func favoritesCanBeDroppedAnywhereAmongThemselves() throws {
        let store = try makeStore()
        for name in ["a.txt", "b.txt", "c.txt"] { store.setFavorite(name, true) }

        store.moveFavorite("a.txt", before: nil)
        #expect(try saved() == ["b.txt", "c.txt", "a.txt"])
        store.moveFavorite("a.txt", before: "b.txt")
        #expect(try saved() == ["a.txt", "b.txt", "c.txt"])
        store.moveFavorite("b.txt", before: "b.txt")
        #expect(try saved() == ["a.txt", "b.txt", "c.txt"])
    }

    @Test func renamingKeepsTheFavoritesPlace() throws {
        let store = try makeStore()
        store.setFavorite("c.txt", true)
        store.setFavorite("a.txt", true)

        store.rename("c.txt", to: "z")

        #expect(try saved() == ["z.txt", "a.txt"])
        #expect(names(store) == ["z.txt", "a.txt", "b.txt", "d.txt"])
    }

    @Test(arguments: [true, false])
    func aRenameElsewhereIsFollowed(isOpen: Bool) throws {
        let store = try makeStore()
        store.setFavorite("c.txt", true)
        store.setFavorite("a.txt", true)
        if isOpen { store.selection = "c.txt" }

        try move("c.txt", "z.txt")
        store.syncWithDisk()

        #expect(try saved() == ["z.txt", "a.txt"])
        #expect(names(store) == ["z.txt", "a.txt", "b.txt", "d.txt"])
    }

    @Test func aDeletedNoteStopsBeingAFavorite() throws {
        let store = try makeStore()
        store.setFavorite("c.txt", true)

        store.moveToTrash("c.txt")

        #expect(try saved() == [])
    }

    @Test func aNewNoteDoesNotInheritAFavorite() throws {
        try save(["Untitled 1.txt"])
        let store = try makeStore()

        store.newNote()

        #expect(store.selection == "Untitled 1.txt")
        #expect(!store.isFavorite("Untitled 1.txt"))
    }

    @Test func aNoteTakingAnUnusedNameDoesNotInheritAFavorite() throws {
        try save(["z.txt"])
        let store = try makeStore()

        store.rename("a.txt", to: "z")

        #expect(try saved() == [])
    }

    /// A note listed by another Mac may arrive after the favorites do.
    @Test func aFavoriteWhoseFileHasNotArrivedIsKept() throws {
        try save(["later.txt", "b.txt"])
        let store = try makeStore()
        store.setFavorite("a.txt", true)

        try home.file("notes/later.txt")
        store.syncWithDisk()

        #expect(store.favoriteNotes.map(\.id) == ["later.txt", "b.txt", "a.txt"])
    }

    @Test(arguments: ["not json", #"{"version": 2, "favorites": []}"#])
    func anUnreadableFileIsNeverOverwritten(contents: String) throws {
        try Data(contents.utf8).write(to: file)
        let store = try makeStore()

        store.setFavorite("a.txt", true)

        #expect(try String(contentsOf: file, encoding: .utf8) == contents)
        #expect(store.errorMessage != nil)
    }

    @Test func anotherFolderHasItsOwnFavorites() throws {
        let store = try makeStore()
        store.setFavorite("a.txt", true)
        let other = try home.directory("other")
        try home.file("other/a.txt")

        store.choose(folder: other)

        #expect(store.favorites.isEmpty)
    }

    @Test func changesWaitForAnEvictedFileToArrive() async throws {
        try save(["d.txt"])
        let evicted = Evicted(file)
        let store = try makeStore(fileSystem: evicted.fileSystem)

        store.setFavorite("b.txt", true)
        #expect(try saved() == ["d.txt"])
        await store.favoritesDownload?.value

        #expect(try saved() == ["d.txt", "b.txt"])
        #expect(names(store) == ["d.txt", "b.txt", "a.txt", "c.txt"])
    }

    @Test func conflictingVersionsAreCombined() async throws {
        try save(["b.txt", "a.txt"])
        let other = try FavoritesFile.encode(["a.txt", "d.txt"])
        let name = FavoritesFile.name
        let resolved = Flag()
        let resolver = ConflictResolver { url in
            guard url.lastPathComponent == name, !resolved.isSet else { return [] }
            return [ConflictVersion(date: Date(), contents: { other }, resolve: { resolved.set() })]
        }

        let store = try makeStore(resolver: resolver)
        await store.conflictCheck?.value

        #expect(resolved.isSet)
        #expect(try saved() == ["b.txt", "a.txt", "d.txt"])
        #expect(store.favorites == ["b.txt", "a.txt", "d.txt"])
        #expect(store.notes.count == 4)
    }
}

/// A file that is in iCloud only until it is downloaded.
private struct Evicted {
    let fileSystem: FileSystem

    init(_ file: URL) {
        let path = file.standardizedFileURL.path(percentEncoded: false)
        let downloaded = Flag()
        fileSystem = FileSystem(
            status: { url in
                var status = FileStatus.of(url)
                if url.standardizedFileURL.path(percentEncoded: false) == path, !downloaded.isSet {
                    status?.isDownloaded = false
                }
                return status
            },
            download: { url in
                downloaded.set()
                return try Data(contentsOf: url)
            }
        )
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}
