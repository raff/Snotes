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

    /// A store on a folder holding the named notes. Deleted files go to a
    /// directory in the temporary home, not to the user's Trash.
    private func makeStore(notes names: [String]) throws -> (NoteStore, URL) {
        let folder = try home.directory("notes")
        let bin = try home.directory("bin")
        for name in names { try home.file("notes/\(name)", name) }
        let store = NoteStore(locator: locator, defaults: defaults) { url in
            try FileManager.default.moveItem(at: url, to: bin.appending(path: url.lastPathComponent))
        }
        store.choose(folder: folder)
        return (store, folder)
    }

    private func filenames(_ folder: URL) throws -> [String] {
        try FileManager.default
            .contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            .sorted()
    }

    @Test func renamingKeepsTheOpenNoteAndItsUnsavedText() throws {
        let (store, folder) = try makeStore(notes: ["a.txt", "m.txt"])
        store.selection = "a.txt"
        let document = try #require(store.selectedDocument)
        document.textDidChange { "unsaved" }

        #expect(store.rename("a.txt", to: "z"))

        #expect(try filenames(folder) == ["m.txt", "z.txt"])
        #expect(store.notes.map(\.title) == ["m", "z"])
        #expect(store.selection == "z.txt")
        #expect(store.selectedDocument === document)
        #expect(try contents(folder.appending(path: "z.txt")) == "unsaved")

        document.textDidChange { "after" }
        store.saveAll()
        #expect(try filenames(folder) == ["m.txt", "z.txt"])
        #expect(try contents(folder.appending(path: "z.txt")) == "after")
        #expect(defaults.string(forKey: NoteStore.selectionDefaultsKey) == "z.txt")
    }

    @Test func renamingAnotherNoteLeavesTheSelection() throws {
        let (store, _) = try makeStore(notes: ["a.txt", "b.txt"])
        store.selection = "a.txt"

        store.rename("b.txt", to: "c.js")

        #expect(store.selection == "a.txt")
        #expect(store.notes.map(\.id) == ["a.txt", "c.js"])
    }

    @Test func renamingNeverOverwrites() throws {
        let (store, folder) = try makeStore(notes: ["a.txt", "b.txt"])

        store.rename("a.txt", to: "B")

        #expect(try filenames(folder) == ["B 2.txt", "b.txt"])
        #expect(try contents(folder.appending(path: "b.txt")) == "b.txt")
        #expect(try contents(folder.appending(path: "B 2.txt")) == "a.txt")
    }

    @Test func renamingCanChangeOnlyTheCase() throws {
        let (store, folder) = try makeStore(notes: ["todo.txt"])
        store.selection = "todo.txt"

        #expect(store.rename("todo.txt", to: "ToDo"))

        #expect(try filenames(folder) == ["ToDo.txt"])
        #expect(store.selection == "ToDo.txt")
        #expect(store.errorMessage == nil)
    }

    @Test(arguments: ["a", "", "  ", "..."])
    func renamingToTheSameOrAnEmptyTitleDoesNothing(title: String) throws {
        let (store, folder) = try makeStore(notes: ["a.txt"])

        #expect(!store.rename("a.txt", to: title))
        #expect(try filenames(folder) == ["a.txt"])
        #expect(store.errorMessage == nil)
    }

    @Test func committingAnUnchangedTitleNeverAddsAnExtension() throws {
        let (store, folder) = try makeStore(notes: ["Makefile"])

        #expect(!store.rename("Makefile", to: "Makefile"))
        #expect(try filenames(folder) == ["Makefile"])
    }

    @Test func renamingAMissingFileReportsAnError() throws {
        let (store, folder) = try makeStore(notes: ["a.txt"])
        try FileManager.default.removeItem(at: folder.appending(path: "a.txt"))

        #expect(!store.rename("a.txt", to: "b"))
        #expect(store.errorMessage != nil)
        #expect(try filenames(folder).isEmpty)
    }

    @Test func trashingSavesFirstAndSelectsTheNeighbour() throws {
        let (store, folder) = try makeStore(notes: ["a.txt", "b.txt", "c.txt"])
        store.selection = "b.txt"
        let document = try #require(store.selectedDocument)
        document.textDidChange { "last words" }

        store.moveToTrash("b.txt")

        #expect(try filenames(folder) == ["a.txt", "c.txt"])
        #expect(try contents(home.url.appending(path: "bin/b.txt")) == "last words")
        #expect(store.selection == "c.txt")
        #expect(document.isDiscarded)

        store.moveToTrash("c.txt")
        #expect(store.selection == "a.txt")
        store.moveToTrash("a.txt")
        #expect(store.selection == nil)
        #expect(store.selectedDocument == nil)

        // A discarded document must not bring its file back.
        document.textDidChange { "ghost" }
        store.saveAll()
        #expect(try filenames(folder).isEmpty)
    }

    @Test func trashingAnotherNoteLeavesTheSelection() throws {
        let (store, _) = try makeStore(notes: ["a.txt", "b.txt"])
        store.selection = "b.txt"

        store.moveToTrash("a.txt")

        #expect(store.selection == "b.txt")
    }

    @Test func aFailedTrashKeepsTheNote() throws {
        let folder = try home.directory("notes")
        try home.file("notes/a.txt")
        let store = NoteStore(locator: locator, defaults: defaults) { _ in
            throw CocoaError(.featureUnsupported)
        }
        store.choose(folder: folder)
        store.selection = "a.txt"

        store.moveToTrash("a.txt")

        #expect(store.errorMessage != nil)
        #expect(try filenames(folder) == ["a.txt"])
        #expect(store.selection == "a.txt")
        #expect(store.selectedDocument?.isDiscarded == false)
    }
}

@MainActor
struct NoteSortTests {
    private func makeStore(_ folder: TemporaryDirectory, defaults: UserDefaults) throws -> NoteStore {
        let store = NoteStore(locator: FolderLocator(homeDirectory: folder.url), defaults: defaults)
        store.choose(folder: try folder.directory("notes"))
        return store
    }

    private func setDates(_ folder: TemporaryDirectory, _ name: String, modified: Int, created: Int) throws {
        try FileManager.default.setAttributes([
            .modificationDate: Date(timeIntervalSince1970: Double(modified)),
            .creationDate: Date(timeIntervalSince1970: Double(created)),
        ], ofItemAtPath: folder.url.appending(path: "notes/\(name)").path)
    }

    @Test func notesCanBeOrderedByDate() throws {
        let folder = try TemporaryDirectory()
        try folder.directory("notes")
        for name in ["a.txt", "b.txt", "c.txt"] { try folder.file("notes/\(name)") }
        // A file cannot be modified before it was made.
        try setDates(folder, "a.txt", modified: 300, created: 100)
        try setDates(folder, "b.txt", modified: 400, created: 300)
        try setDates(folder, "c.txt", modified: 250, created: 200)
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let store = try makeStore(folder, defaults: defaults)
        #expect(store.notes.map(\.id) == ["a.txt", "b.txt", "c.txt"])

        store.sort = .modified
        #expect(store.notes.map(\.id) == ["b.txt", "a.txt", "c.txt"])

        store.sort = .created
        #expect(store.notes.map(\.id) == ["b.txt", "c.txt", "a.txt"])
    }

    @Test func favoritesStayFirstAndTheChoiceIsRemembered() throws {
        let folder = try TemporaryDirectory()
        try folder.directory("notes")
        for name in ["a.txt", "b.txt", "c.txt"] { try folder.file("notes/\(name)") }
        try setDates(folder, "a.txt", modified: 100, created: 1)
        try setDates(folder, "b.txt", modified: 300, created: 1)
        try setDates(folder, "c.txt", modified: 200, created: 1)
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let store = try makeStore(folder, defaults: defaults)
        store.setFavorite("a.txt", true)
        store.sort = .modified

        #expect(store.notes.map(\.id) == ["a.txt", "b.txt", "c.txt"])

        let again = try makeStore(folder, defaults: defaults)
        #expect(again.sort == .modified)
    }

    @Test func notesWithTheSameDateAreInTitleOrder() throws {
        let folder = try TemporaryDirectory()
        try folder.directory("notes")
        for name in ["Untitled 10.txt", "Untitled 9.txt"] { try folder.file("notes/\(name)") }
        try setDates(folder, "Untitled 10.txt", modified: 5, created: 5)
        try setDates(folder, "Untitled 9.txt", modified: 5, created: 5)
        let store = try makeStore(folder, defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
        store.sort = .modified

        #expect(store.notes.map(\.id) == ["Untitled 9.txt", "Untitled 10.txt"])
    }
}
