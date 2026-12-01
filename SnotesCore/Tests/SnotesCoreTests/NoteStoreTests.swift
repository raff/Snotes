import Foundation
import Testing
@testable import SnotesCore

@MainActor
final class NoteStoreTests {
    private let home: TemporaryDirectory
    private let defaults: UserDefaults
    private let locator: FolderLocator

    init() throws {
        home = try TemporaryDirectory()
        // A path as the suite name keeps the preferences inside the temporary
        // directory instead of ~/Library/Preferences.
        let suite = home.url.appending(path: "defaults").path(percentEncoded: false)
        defaults = try #require(UserDefaults(suiteName: suite))
        locator = FolderLocator(homeDirectory: home.url)
    }

    private var savedPath: String? {
        defaults.string(forKey: NoteStore.folderDefaultsKey)
    }

    private func makeStore() -> NoteStore {
        NoteStore(locator: locator, defaults: defaults)
    }

    private func makeICloudDrive() throws {
        try FileManager.default.createDirectory(
            at: locator.iCloudDriveRoot,
            withIntermediateDirectories: true
        )
    }

    @Test func firstLaunchCreatesTheICloudFolder() throws {
        try makeICloudDrive()
        let store = makeStore()

        store.open()

        #expect(store.state == .ready(locator.iCloudFolder))
        #expect(FolderLocator.isDirectory(locator.iCloudFolder))
        #expect(savedPath == locator.iCloudFolder.path(percentEncoded: false))
    }

    @Test func withoutICloudNothingIsCreatedUntilTheUserAgrees() {
        let store = makeStore()

        store.open()

        #expect(store.state == .needsLocalFolder(locator.localFolder))
        #expect(!FolderLocator.isDirectory(locator.localFolder))
        #expect(savedPath == nil)

        store.useLocalFolder()

        #expect(store.state == .ready(locator.localFolder))
        #expect(savedPath == locator.localFolder.path(percentEncoded: false))
    }

    @Test func aMissingSavedFolderIsReportedNotReplaced() throws {
        try makeICloudDrive()
        let gone = home.url.appending(path: "gone", directoryHint: .isDirectory)
        let path = gone.path(percentEncoded: false)
        defaults.set(path, forKey: NoteStore.folderDefaultsKey)
        let store = makeStore()

        store.open()

        guard case .missingFolder = store.state else {
            Issue.record("unexpected state \(store.state)")
            return
        }
        #expect(!FolderLocator.isDirectory(locator.iCloudFolder))
        #expect(savedPath == path)
    }

    @Test func refreshPicksUpChangesAndDropsAStaleSelection() throws {
        let folder = try home.directory("notes")
        let first = try home.file("notes/first.txt")
        let store = makeStore()
        store.choose(folder: folder)
        store.selection = store.notes.first?.id

        try home.file("notes/second.txt")
        store.refresh()

        #expect(store.notes.map(\.title) == ["first", "second"])
        #expect(store.selection == store.notes.first?.id)

        try FileManager.default.removeItem(at: first)
        store.refresh()

        #expect(store.notes.map(\.title) == ["second"])
        #expect(store.selection == nil)
    }

    @Test func refreshReportsAFolderThatDisappeared() throws {
        let folder = try home.directory("notes")
        try home.file("notes/first.txt")
        let store = makeStore()
        store.choose(folder: folder)

        try FileManager.default.removeItem(at: folder)
        store.refresh()

        #expect(store.state == .missingFolder(folder))
        #expect(store.notes.isEmpty)
    }

    @Test func refreshRecoversWhenTheFolderReturns() throws {
        let folder = home.url.appending(path: "later", directoryHint: .isDirectory)
        defaults.set(folder.path(percentEncoded: false), forKey: NoteStore.folderDefaultsKey)
        let store = makeStore()
        store.open()

        try home.directory("later")
        try home.file("later/back.txt")
        store.refresh()

        #expect(store.notes.map(\.title) == ["back"])
    }

    private func contents(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    @Test func newNotesAreNumberedAfterTheHighestAndSelected() throws {
        let folder = try home.directory("notes")
        try home.file("notes/Untitled 7.txt")
        try home.file("notes/untitled 3.txt")
        try home.file("notes/Untitled 20.js")
        let store = makeStore()
        store.choose(folder: folder)

        let document = store.newNote()

        #expect(store.selection == "Untitled 8.txt")
        #expect(document?.url.lastPathComponent == "Untitled 8.txt")
        #expect(store.notes.map(\.title).contains("Untitled 8"))
        store.newNote()
        #expect(store.selection == "Untitled 9.txt")
    }

    @Test func theFirstNoteIsUntitled1() throws {
        let store = makeStore()
        store.choose(folder: try home.directory("notes"))

        store.newNote()

        #expect(store.selection == "Untitled 1.txt")
    }

    @Test func switchingNotesSaves() throws {
        let folder = try home.directory("notes")
        let first = try home.file("notes/first.txt")
        try home.file("notes/second.txt")
        let store = makeStore()
        store.choose(folder: folder)
        store.selection = "first.txt"

        store.selectedDocument?.textDidChange { "edited" }
        store.selection = "second.txt"

        #expect(try contents(first) == "edited")
    }

    @Test func refreshSavesEditsEvenIfTheFileWasDeleted() throws {
        let folder = try home.directory("notes")
        let file = try home.file("notes/a.txt")
        let store = makeStore()
        store.choose(folder: folder)
        store.selection = "a.txt"

        store.selectedDocument?.textDidChange { "mine" }
        try FileManager.default.removeItem(at: file)
        store.refresh()

        #expect(try contents(file) == "mine")
        #expect(store.selection == "a.txt")
    }

    @Test func aConflictCopyAppearsInTheList() throws {
        let folder = try home.directory("notes")
        try home.file("notes/a.txt", "base")
        let store = makeStore()
        store.choose(folder: folder)
        store.selection = "a.txt"

        store.selectedDocument?.textDidChange { "mine" }
        try home.file("notes/a.txt", "theirs")
        store.saveAll()

        #expect(store.notes.count == 2)
        #expect(store.selectedDocument?.text == "theirs")
    }

    @Test func unsavedTextSurvivesALostFolder() throws {
        let folder = try home.directory("notes")
        try home.file("notes/a.txt")
        let store = makeStore()
        store.choose(folder: folder)
        store.selection = "a.txt"
        store.selectedDocument?.textDidChange { "precious" }

        let moved = home.url.appending(path: "moved")
        try FileManager.default.moveItem(at: folder, to: moved)
        store.refresh()

        #expect(store.state == .missingFolder(folder))
        #expect(store.unsavedFilenames == ["a.txt"])
        #expect(!store.saveAll())

        try FileManager.default.moveItem(at: moved, to: folder)
        store.refresh()

        #expect(store.unsavedFilenames.isEmpty)
        #expect(try contents(folder.appending(path: "a.txt")) == "precious")
    }

    @Test func choosingAnotherFolderSavesFirst() throws {
        let old = try home.directory("old")
        let file = try home.file("old/a.txt")
        let store = makeStore()
        store.choose(folder: old)
        store.selection = "a.txt"
        store.selectedDocument?.textDidChange { "edited" }

        store.choose(folder: try home.directory("new"))

        #expect(try contents(file) == "edited")
        #expect(store.selectedDocument == nil)
    }

    @Test func reopensTheLastSelectedNote() throws {
        let folder = try home.directory("notes")
        try home.file("notes/a.txt")
        try home.file("notes/b.txt")
        let first = makeStore()
        first.choose(folder: folder)
        first.selection = "b.txt"

        let second = makeStore()
        second.open()

        #expect(second.selection == "b.txt")
        #expect(second.selectedDocument != nil)
    }
}
