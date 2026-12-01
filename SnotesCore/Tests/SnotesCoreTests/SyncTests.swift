import Foundation
import Testing
@testable import SnotesCore

/// Changes made to the folder by iCloud or another program.
@MainActor
struct SyncTests {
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
        notes: [String],
        selecting selected: String? = nil,
        watching: Bool = false,
        resolver: ConflictResolver = ConflictResolver()
    ) throws -> NoteStore {
        for name in notes { try write(name, name) }
        let store = NoteStore(
            locator: FolderLocator(homeDirectory: home.url),
            defaults: defaults,
            watchesFolder: watching,
            resolver: resolver
        )
        store.choose(folder: folder)
        store.selection = selected
        return store
    }

    private func url(_ name: String) -> URL { folder.appending(path: name) }
    private func write(_ name: String, _ text: String) throws { try home.file("notes/\(name)", text) }
    private func read(_ name: String) throws -> String {
        try String(contentsOf: url(name), encoding: .utf8)
    }
    private func move(_ from: String, _ to: String) throws {
        try FileManager.default.moveItem(at: url(from), to: url(to))
    }
    private func remove(_ name: String) throws {
        try FileManager.default.removeItem(at: url(name))
    }
    private func filenames() throws -> [String] {
        try FileManager.default
            .contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            .sorted()
    }

    @Test func newContentsAreLoadedWhenThereAreNoEdits() throws {
        let store = try makeStore(notes: ["a.txt"], selecting: "a.txt")

        try write("a.txt", "from elsewhere")
        store.syncWithDisk()

        #expect(store.selectedDocument?.text == "from elsewhere")
    }

    @Test func newContentsWithEditsMakeAConflictCopyAtOnce() throws {
        let store = try makeStore(notes: ["a.txt"], selecting: "a.txt")
        store.selectedDocument?.textDidChange { "mine" }

        try write("a.txt", "theirs, longer")
        store.syncWithDisk()

        let copy = try #require(store.selectedDocument?.conflict?.copyName)
        #expect(try read(copy) == "mine")
        #expect(store.selectedDocument?.text == "theirs, longer")
        #expect(store.notes.map(\.id).contains(copy))
    }

    @Test func editsAreNotSavedEarlyWhenTheFileIsUnchanged() throws {
        let store = try makeStore(notes: ["a.txt"], selecting: "a.txt")
        store.selectedDocument?.textDidChange { "typing" }

        store.syncWithDisk()

        #expect(store.selectedDocument?.isDirty == true)
        #expect(try read("a.txt") == "a.txt")
    }

    @Test func aDeletedNoteWithEditsIsRecreated() throws {
        let store = try makeStore(notes: ["a.txt"], selecting: "a.txt")
        store.selectedDocument?.textDidChange { "mine" }

        try remove("a.txt")
        store.syncWithDisk()

        #expect(try read("a.txt") == "mine")
        #expect(store.selection == "a.txt")
    }

    @Test func aDeletedNoteWithoutEditsLeavesTheList() throws {
        let store = try makeStore(notes: ["a.txt", "b.txt"], selecting: "a.txt")
        let document = try #require(store.selectedDocument)

        try remove("a.txt")
        store.syncWithDisk()

        #expect(store.notes.map(\.id) == ["b.txt"])
        #expect(store.selection == nil)
        #expect(store.selectedDocument == nil)
        #expect(document.isDiscarded)

        store.syncWithDisk()
        #expect(store.selection == nil)
    }

    @Test func newFilesAppear() throws {
        let store = try makeStore(notes: ["a.txt"], selecting: "a.txt")

        try write("b.txt", "b")
        store.syncWithDisk()

        #expect(store.notes.map(\.id) == ["a.txt", "b.txt"])
        #expect(store.selection == "a.txt")
    }

    @Test(arguments: ["z.txt", "A.txt", "a.md"])
    func aRenameIsFollowed(newName: String) throws {
        let store = try makeStore(notes: ["a.txt", "m.txt"], selecting: "a.txt")
        let document = try #require(store.selectedDocument)

        try move("a.txt", newName)
        store.syncWithDisk()

        #expect(store.selection == newName)
        #expect(store.selectedDocument === document)
        #expect(document.url.lastPathComponent == newName)
        #expect(defaults.string(forKey: NoteStore.selectionDefaultsKey) == newName)
        #expect(try filenames().count == 2)
    }

    @Test func editsFollowARename() throws {
        let store = try makeStore(notes: ["a.txt"], selecting: "a.txt")
        store.selectedDocument?.textDidChange { "mine" }

        try move("a.txt", "z.txt")
        store.syncWithDisk()
        store.saveAll()

        #expect(try filenames() == ["z.txt"])
        #expect(try read("z.txt") == "mine")
        #expect(store.selection == "z.txt")
        #expect(store.selectedDocument?.conflict == nil)
    }

    /// The autosave timer can fire before the rename has been noticed.
    @Test func savingFollowsARenameNotYetNoticed() throws {
        let store = try makeStore(notes: ["a.txt"], selecting: "a.txt")
        store.selectedDocument?.textDidChange { "mine" }
        try move("a.txt", "z.txt")

        #expect(store.selectedDocument?.save() == true)

        #expect(try filenames() == ["z.txt"])
        #expect(try read("z.txt") == "mine")
        #expect(store.selection == "z.txt")
        #expect(store.notes.map(\.id) == ["z.txt"])
    }

    @Test func aRenameWithChangedContentsIsFollowedAndLoaded() throws {
        let store = try makeStore(notes: ["a.txt"], selecting: "a.txt")
        store.selectedDocument?.textDidChange { "mine" }

        try move("a.txt", "z.txt")
        // Written in place, as the same file.
        let handle = try FileHandle(forWritingTo: url("z.txt"))
        try handle.write(contentsOf: Data("theirs, and longer".utf8))
        try handle.close()
        store.syncWithDisk()

        let copy = try #require(store.selectedDocument?.conflict?.copyName)
        #expect(copy.hasPrefix("z (conflict "))
        #expect(try read(copy) == "mine")
        #expect(store.selectedDocument?.text == "theirs, and longer")
    }

    @Test func aRenameOntoAnotherOpenNotesNameIsFollowed() throws {
        let store = try makeStore(notes: ["a.txt", "b.txt"], selecting: "a.txt")
        let first = try #require(store.selectedDocument)
        store.selection = "b.txt"

        try remove("a.txt")
        try move("b.txt", "a.txt")
        store.syncWithDisk()

        #expect(store.selection == "a.txt")
        #expect(store.selectedDocument?.text == "b.txt")
        #expect(first.isDiscarded)
    }

    /// Editors that keep a backup rename the original and write a new file.
    @Test func aFileReplacedUnderTheSameNameIsReloadedNotFollowed() throws {
        let store = try makeStore(notes: ["a.txt"], selecting: "a.txt")

        try move("a.txt", "a.bak")
        try write("a.txt", "new version")
        store.syncWithDisk()

        #expect(store.selection == "a.txt")
        #expect(store.selectedDocument?.text == "new version")
    }

    @Test func aMissingFolderIsReported() throws {
        let store = try makeStore(notes: ["a.txt"], selecting: "a.txt")

        try FileManager.default.removeItem(at: folder)
        store.syncWithDisk()

        #expect(store.state == .missingFolder(folder))
    }

    @Test func cloudConflictVersionsBecomeNotes() async throws {
        let resolved = Counter()
        let resolver = ConflictResolver { url in
            guard url.lastPathComponent == "a.txt", resolved.value == 0 else { return [] }
            return [ConflictVersion(
                date: Date(timeIntervalSince1970: 0),
                contents: { Data("other Mac".utf8) },
                resolve: { resolved.increment() }
            )]
        }
        let store = try makeStore(notes: ["a.txt"], selecting: "a.txt", resolver: resolver)

        await store.conflictCheck?.value

        let notice = try #require(store.selectedDocument?.conflict)
        #expect(notice.origin == .iCloud)
        #expect(try read(notice.copyName) == "other Mac")
        #expect(try read("a.txt") == "a.txt")
        #expect(store.notes.count == 2)
        #expect(resolved.value == 1)
    }

    /// Uses the real watcher, with writes that bypass file coordination.
    @Test func theFolderIsWatched() async throws {
        let store = try makeStore(notes: ["a.txt"], selecting: "a.txt", watching: true)
        defer { store.stopWatching() }
        // Let the event stream start.
        try await Task.sleep(for: .milliseconds(500))

        try write("b.txt", "b")
        try await eventually { store.notes.map(\.id) == ["a.txt", "b.txt"] }

        try write("a.txt", "changed outside")
        try await eventually { store.selectedDocument?.text == "changed outside" }

        try move("a.txt", "c.txt")
        try await eventually { store.selection == "c.txt" }

        try remove("b.txt")
        try await eventually { store.notes.map(\.id) == ["c.txt"] }
    }

    private func eventually(_ condition: () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(10)
        while !condition(), ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(condition())
    }
}

struct ConflictResolverTests {
    private let folder: TemporaryDirectory

    init() throws {
        folder = try TemporaryDirectory()
    }

    private static func version(_ text: String?, resolved: Counter) -> ConflictVersion {
        ConflictVersion(
            date: Date(timeIntervalSince1970: 0),
            contents: {
                guard let text else { throw CocoaError(.fileReadUnknown) }
                return Data(text.utf8)
            },
            resolve: { resolved.increment() }
        )
    }

    @Test func copiesEachDistinctVersionOnce() async throws {
        let url = try folder.file("a.js", "current")
        let resolved = Counter()
        let resolver = ConflictResolver { _ in
            ["one", "current", "two", "one"].map { Self.version($0, resolved: resolved) }
        }

        let copies = await resolver.resolve([url])

        #expect(try copies.map { try String(contentsOf: $0.copy, encoding: .utf8) } == ["one", "two"])
        #expect(copies.allSatisfy { $0.copy.lastPathComponent.hasPrefix("a (conflict ") })
        #expect(copies.allSatisfy { $0.copy.pathExtension == "js" })
        #expect(resolved.value == 4)
    }

    @Test func aVersionThatCannotBeReadStaysUnresolved() async throws {
        let url = try folder.file("a.txt", "current")
        let resolved = Counter()
        let resolver = ConflictResolver { _ in
            [nil, "ok"].map { Self.version($0, resolved: resolved) }
        }

        let copies = await resolver.resolve([url])

        #expect(copies.count == 1)
        #expect(resolved.value == 1)
    }

    @Test func realFilesWithoutConflictsAreLeftAlone() async throws {
        let url = try folder.file("a.txt", "current")

        #expect(await ConflictResolver().resolve([url]).isEmpty)
    }
}

/// Eviction and downloading, with an imitation of iCloud.
@MainActor
struct DownloadTests {
    private let folder: TemporaryDirectory
    private let cloud = FakeCloud()

    init() throws {
        folder = try TemporaryDirectory()
    }

    private func document(_ url: URL) -> NoteDocument {
        NoteDocument(url: url, fileSystem: cloud.fileSystem)
    }

    @Test func anEvictedNoteIsFetchedWithoutWaiting() async throws {
        let url = try folder.file("a.txt", "remote text")
        cloud.evict(url)

        let note = document(url)
        #expect(note.content == .downloading)
        note.textDidChange { "ignored" }
        #expect(!note.isDirty)
        note.reloadIfClean()

        cloud.deliver(url)
        await note.download?.value

        #expect(note.content == .text)
        #expect(note.text == "remote text")
        #expect(cloud.downloadCount == 1)
    }

    @Test func aFailedDownloadCanBeRetried() async throws {
        let url = try folder.file("a.txt", "remote text")
        cloud.evict(url)
        cloud.isOffline = true
        let note = document(url)

        await note.download?.value
        guard case .unavailable = note.content else {
            Issue.record("unexpected content \(note.content)")
            return
        }

        cloud.isOffline = false
        note.reloadIfClean()
        cloud.deliver(url)
        await note.download?.value

        #expect(note.text == "remote text")
    }

    @Test func evictionAloneKeepsTheText() throws {
        let url = try folder.file("a.txt", "text")
        let note = document(url)

        cloud.evict(url)
        note.reloadIfClean()

        #expect(note.content == .text)
        #expect(note.text == "text")
        #expect(note.download == nil)
    }

    @Test func editsAreKeptApartFromANewerVersionNotYetDownloaded() async throws {
        let url = try folder.file("a.txt", "base")
        let note = document(url)
        note.textDidChange { "mine" }

        try folder.file("a.txt", "newer, from elsewhere")
        cloud.evict(url)
        #expect(note.save())

        let copy = try #require(note.conflict?.copyName)
        let saved = folder.url.appending(path: copy)
        #expect(try String(contentsOf: saved, encoding: .utf8) == "mine")
        #expect(try String(contentsOf: url, encoding: .utf8) == "newer, from elsewhere")
        #expect(!note.isDirty)
        #expect(note.content == .downloading)

        cloud.deliver(url)
        await note.download?.value
        #expect(note.text == "newer, from elsewhere")
    }

    @Test func editsToAnUnchangedEvictedFileReplaceIt() throws {
        let url = try folder.file("a.txt", "base")
        let note = document(url)
        note.textDidChange { "mine" }

        cloud.evict(url)
        #expect(note.save())

        #expect(try String(contentsOf: url, encoding: .utf8) == "mine")
        #expect(note.conflict == nil)
        #expect(cloud.downloadCount == 0)
    }

    @Test func aRenameDuringADownloadIsFollowed() async throws {
        let url = try folder.file("a.txt", "remote text")
        cloud.evict(url)
        let note = document(url)

        let renamed = folder.url.appending(path: "b.txt")
        try FileManager.default.moveItem(at: url, to: renamed)
        cloud.evict(renamed)
        note.followRename()
        cloud.deliver(renamed)
        await note.download?.value

        #expect(note.url.lastPathComponent == "b.txt")
        #expect(note.text == "remote text")
    }

    @Test func aHugeFileIsNotDownloaded() throws {
        let url = folder.url.appending(path: "big.txt")
        try Data(count: NoteDocument.sizeLimit + 1).write(to: url)
        cloud.evict(url)

        let note = document(url)

        #expect(note.download == nil)
        #expect(cloud.downloadCount == 0)
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}

/// Marks files as evicted and holds their downloads until they are delivered.
final class FakeCloud: @unchecked Sendable {
    private let lock = NSLock()
    private var evicted: Set<String> = []
    private var offline = false
    private var downloads = 0

    var isOffline: Bool {
        get { lock.withLock { offline } }
        set { lock.withLock { offline = newValue } }
    }
    var downloadCount: Int { lock.withLock { downloads } }

    private func name(_ url: URL) -> String { url.lastPathComponent }
    private func isEvicted(_ url: URL) -> Bool { lock.withLock { evicted.contains(name(url)) } }
    func evict(_ url: URL) { lock.withLock { _ = evicted.insert(name(url)) } }
    func deliver(_ url: URL) { lock.withLock { _ = evicted.remove(name(url)) } }

    var fileSystem: FileSystem {
        FileSystem(
            status: { url in
                var status = FileStatus.of(url)
                status?.isDownloaded = !self.isEvicted(url)
                return status
            },
            download: { url in
                self.lock.withLock { self.downloads += 1 }
                while self.isEvicted(url) {
                    if self.isOffline { throw URLError(.notConnectedToInternet) }
                    try await Task.sleep(for: .milliseconds(2))
                }
                return try Data(contentsOf: url)
            }
        )
    }
}
