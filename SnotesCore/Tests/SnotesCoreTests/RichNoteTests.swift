import AppKit
import Foundation
import Testing
@testable import SnotesCore

@MainActor
struct RichNoteTests {
    private let folder: TemporaryDirectory
    private let rtf = #"{\rtf1\ansi Hello \b world\b0 !}"#

    init() throws {
        folder = try TemporaryDirectory()
    }

    @Test func rtfFilesAreRichNotesWithoutTheExtensionInTheTitle() {
        #expect(Note.title(forFilename: "Plan.rtf") == "Plan")
        #expect(NoteFormat(fileExtension: "RTF") == .richText)
    }

    @Test func aRichNoteShowsItsTextWithoutFormatting() throws {
        let document = NoteDocument(url: try folder.file("a.rtf", rtf))

        #expect(document.isRich)
        #expect(document.content == .text)
        #expect(document.text == "Hello world!")
        #expect(document.richData == Data(rtf.utf8))
    }

    @Test func anEmptyRichFileIsAnEmptyNote() throws {
        let document = NoteDocument(url: try folder.file("a.rtf"))

        #expect(document.content == .text)
        #expect(document.text == "")
    }

    @Test func aRichNoteSavesWhatTheEditorSupplies() throws {
        let url = try folder.file("a.rtf", rtf)
        let document = NoteDocument(url: url)
        let edited = Data(#"{\rtf1\ansi New}"#.utf8)

        document.textDidChange({ "New" }, rich: { edited })

        #expect(document.save())
        #expect(try Data(contentsOf: url) == edited)
        #expect(document.text == "New")
    }

    @Test func aFileThatIsNotRTFCannotBeEdited() throws {
        let document = NoteDocument(url: try folder.file("a.rtf", "just text"))

        guard case .unavailable = document.content else {
            Issue.record("expected the note to be unavailable")
            return
        }
    }

    @Test func renamingKeepsARichNoteRich() {
        #expect(NoteName.filename(forTitle: "Plan", replacing: "Old.rtf") == "Plan.rtf")
        #expect(NoteName.filename(forTitle: "Plan", replacing: "Old.txt") == "Plan.txt")
    }

    @Test func aNewRichNoteIsCreatedAndSelected() throws {
        let store = NoteStore(
            locator: FolderLocator(homeDirectory: folder.url),
            defaults: try #require(UserDefaults(suiteName: UUID().uuidString))
        )
        store.choose(folder: try folder.directory("notes"))

        let document = store.newNote(format: .richText)

        #expect(store.selection == "Untitled 1.rtf")
        #expect(document?.isRich == true)
        #expect(store.notes.first?.format == .richText)
    }

    @Test func searchReadsTheTextOfRichNotes() async throws {
        let url = try folder.file("a.rtf", rtf)
        let cache = NoteTextCache()

        #expect(await cache.text(of: url) == .text("Hello world!"))
    }
}

@MainActor
struct RichFontTests {
    @Test func readsTheFontTable() {
        let rtf = #"{\rtf1\ansi{\fonttbl\f0\fswiss\fcharset0 Helvetica;\f1\froman\fcharset0 Palatino Linotype;}\f0 Hi}"#

        #expect(RichText.fontNames(in: Data(rtf.utf8)) == ["Helvetica", "Palatino Linotype"])
    }

    @Test func readsAFontTableWithGroupsAndExtras() {
        let rtf = #"{\rtf1{\fonttbl{\f0\fnil Calibri;}{\f1{\*\falt Arial}\fswiss Segoe UI;}}\f0 Hi}"#

        #expect(RichText.fontNames(in: Data(rtf.utf8)) == ["Calibri", "Segoe UI"])
    }

    @Test func noFontTableMeansNoFonts() {
        #expect(RichText.fontNames(in: Data(#"{\rtf1 Hi}"#.utf8)).isEmpty)
    }

    @Test func aNoteNamesTheFontsItLacks() throws {
        let folder = try TemporaryDirectory()
        let rtf = #"{\rtf1\ansi{\fonttbl\f0\fswiss Helvetica;\f1\froman Nonexistent Serif XYZ;}\f1 Hi}"#
        let document = NoteDocument(url: try folder.file("a.rtf", rtf))

        #expect(document.missingFonts == ["Nonexistent Serif XYZ"])
        #expect(document.isLockedForMissingFonts)
        document.acceptsFontLoss = true
        #expect(!document.isLockedForMissingFonts)
    }

    @Test func fontsTheSystemWritesAreInstalled() throws {
        let text = NSMutableAttributedString(string: "Hi ", attributes: [.font: NSFont.systemFont(ofSize: 14)])
        text.append(NSAttributedString(string: "there", attributes: [
            .font: NSFont.boldSystemFont(ofSize: 14),
        ]))
        text.append(NSAttributedString(string: " code", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
        ]))
        let data = try text.data(
            from: NSRange(location: 0, length: text.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )

        #expect(!RichText.fontNames(in: data).isEmpty)
        #expect(RichText.missingFonts(in: data).isEmpty)
    }
}

@MainActor
struct ConvertNoteTests {
    private func makeStore(_ folder: TemporaryDirectory) throws -> NoteStore {
        let store = NoteStore(
            locator: FolderLocator(homeDirectory: folder.url),
            defaults: try #require(UserDefaults(suiteName: UUID().uuidString))
        )
        store.choose(folder: try folder.directory("notes"))
        return store
    }

    @Test func aConvertedNoteReplacesTheOriginalAndKeepsItsStar() throws {
        let folder = try TemporaryDirectory()
        try folder.directory("notes")
        try folder.file("notes/Plan.txt", "hello")
        try folder.file("notes/Other.txt")
        let store = try makeStore(folder)
        store.setFavorite("Plan.txt", true)

        #expect(store.convert("Plan.txt", to: .richText, contents: Data(#"{\rtf1 hello}"#.utf8)))

        #expect(store.notes.map(\.id).sorted() == ["Other.txt", "Plan.rtf"])
        #expect(store.selection == "Plan.rtf")
        #expect(store.isFavorite("Plan.rtf"))
        #expect(!store.isFavorite("Plan.txt"))
        #expect(!FileManager.default.fileExists(atPath: folder.url.appending(path: "notes/Plan.txt").path))
    }

    @Test func aPlainNoteBecomesMarkdownWithItsTextUnchanged() throws {
        let folder = try TemporaryDirectory()
        try folder.directory("notes")
        try folder.file("notes/Plan.txt", "# hello")
        let store = try makeStore(folder)

        #expect(store.convert("Plan.txt", to: .markdown, contents: Data("# hello".utf8)))

        #expect(store.notes.map(\.id) == ["Plan.md"])
        #expect(store.notes.first?.format == .markdown)
        #expect(store.notes.first?.title == "Plan")
        #expect(store.selectedDocument?.text == "# hello")
    }

    @Test func aNewMarkdownNoteIsAnMdFile() throws {
        let folder = try TemporaryDirectory()
        try folder.directory("notes")
        let store = try makeStore(folder)

        let document = try #require(store.newNote(format: .markdown))

        #expect(document.url.lastPathComponent == "Untitled 1.md")
        #expect(!document.isRich)
    }

    @Test func aNameInUseGetsANumber() throws {
        let folder = try TemporaryDirectory()
        try folder.directory("notes")
        try folder.file("notes/Plan.txt", "a")
        try folder.file("notes/Plan.rtf", #"{\rtf1 b}"#)
        let store = try makeStore(folder)

        #expect(store.convert("Plan.txt", to: .richText, contents: Data(#"{\rtf1 a}"#.utf8)))

        #expect(store.notes.map(\.id).sorted() == ["Plan 2.rtf", "Plan.rtf"])
    }

    @Test func unsavedEditsAreKeptBeforeConverting() throws {
        let folder = try TemporaryDirectory()
        try folder.directory("notes")
        try folder.file("notes/Plan.txt", "old")
        let store = try makeStore(folder)
        store.selection = "Plan.txt"
        let document = try #require(store.selectedDocument)
        document.textDidChange { "new" }

        #expect(store.convert("Plan.txt", to: .richText, contents: Data("{}".utf8)))
        #expect(document.isDiscarded)
    }

    @Test func theSameFormatIsRefused() throws {
        let folder = try TemporaryDirectory()
        try folder.directory("notes")
        try folder.file("notes/Plan.txt", "a")
        let store = try makeStore(folder)

        #expect(!store.convert("Plan.txt", to: .plainText, contents: Data()))
    }
}

@MainActor
struct ImportNoteTests {
    private func makeStore(_ home: TemporaryDirectory, trashed: @escaping (URL) -> Void = { _ in }) throws -> NoteStore {
        let store = NoteStore(
            locator: FolderLocator(homeDirectory: home.url),
            defaults: try #require(UserDefaults(suiteName: UUID().uuidString)),
            trash: { trashed($0) }
        )
        store.choose(folder: try home.directory("notes"))
        return store
    }

    @Test func aTextFileIsCopiedInAndTheOriginalStays() throws {
        let home = try TemporaryDirectory()
        let source = try home.file("elsewhere.md", "# Hello")
        let store = try makeStore(home)

        store.importNote(from: source, moving: false)

        #expect(store.selection == "elsewhere.md")
        #expect(store.selectedDocument?.text == "# Hello")
        #expect(FileManager.default.fileExists(atPath: source.path))
    }

    @Test func movingSendsTheOriginalToTheTrash() throws {
        let home = try TemporaryDirectory()
        let source = try home.file("elsewhere.txt", "hi")
        var trashed: [URL] = []
        let store = try makeStore(home) { trashed.append($0) }

        store.importNote(from: source, moving: true)

        #expect(store.notes.map(\.id) == ["elsewhere.txt"])
        #expect(trashed.map(\.lastPathComponent) == ["elsewhere.txt"])
    }

    @Test func aNameInUseGetsANumber() throws {
        let home = try TemporaryDirectory()
        try home.directory("notes")
        try home.file("notes/Plan.txt", "mine")
        let source = try home.file("Plan.txt", "theirs")
        let store = try makeStore(home)

        store.importNote(from: source, moving: false)

        #expect(store.notes.map(\.id).sorted() == ["Plan 2.txt", "Plan.txt"])
        #expect(store.selectedDocument?.text == "theirs")
    }

    @Test func exportingCopiesTheNoteWithItsUnsavedText() throws {
        let home = try TemporaryDirectory()
        let source = try home.file("elsewhere.txt", "old")
        let store = try makeStore(home)
        store.importNote(from: source, moving: false)
        store.selectedDocument?.textDidChange { "new" }
        let destination = try home.file("copy.txt", "replaced")

        store.exportNote("elsewhere.txt", to: destination)

        #expect(try String(contentsOf: destination, encoding: .utf8) == "new")
        #expect(store.notes.map(\.id) == ["elsewhere.txt"])
        #expect(store.errorMessage == nil)
    }

    @Test func exportingIntoTheNotesFolderIsRefused() throws {
        let home = try TemporaryDirectory()
        try home.directory("notes")
        try home.file("notes/A.txt", "a")
        let other = try home.file("notes/B.txt", "b")
        let store = try makeStore(home)

        store.exportNote("A.txt", to: other)

        #expect(try String(contentsOf: other, encoding: .utf8) == "b")
        #expect(store.errorMessage?.contains("outside the notes folder") == true)
    }

    @Test func aFileThatIsNotTextIsRefused() throws {
        let home = try TemporaryDirectory()
        let source = home.url.appending(path: "image.png")
        try Data([0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 1]).write(to: source)
        let store = try makeStore(home)

        store.importNote(from: source, moving: false)

        #expect(store.notes.isEmpty)
        #expect(store.errorMessage?.contains("not a text file") == true)
    }

    @Test func richFilesAreCheckedAsRTF() throws {
        let home = try TemporaryDirectory()
        let good = try home.file("good.rtf", #"{\rtf1 Hi}"#)
        let bad = try home.file("bad.rtf", "plain words")
        let store = try makeStore(home)

        store.importNote(from: bad, moving: false)
        #expect(store.notes.isEmpty)

        store.importNote(from: good, moving: false)
        #expect(store.notes.map(\.id) == ["good.rtf"])
    }

    @Test func aFileAlreadyInTheFolderIsJustSelected() throws {
        let home = try TemporaryDirectory()
        try home.directory("notes")
        let inside = try home.file("notes/a.txt", "x")
        try home.file("notes/b.txt", "y")
        let store = try makeStore(home)
        store.selection = "b.txt"

        store.importNote(from: inside, moving: true)

        #expect(store.selection == "a.txt")
        #expect(store.notes.count == 2)
    }

    @Test func aHiddenFileGetsAVisibleName() throws {
        let home = try TemporaryDirectory()
        let source = try home.file(".env", "KEY=1")
        let store = try makeStore(home)

        store.importNote(from: source, moving: false)

        #expect(store.notes.map(\.id) == ["env"])
    }

    @Test func aNewNoteCanStartWithText() throws {
        let home = try TemporaryDirectory()
        let store = try makeStore(home)

        let document = store.newNote(contents: Data("dropped".utf8))

        #expect(document?.text == "dropped")
    }
}

@MainActor
struct ImportProblemTests {
    @Test func textIsFineAndABinaryFileIsNot() throws {
        let home = try TemporaryDirectory()
        let store = NoteStore(
            locator: FolderLocator(homeDirectory: home.url),
            defaults: try #require(UserDefaults(suiteName: UUID().uuidString))
        )
        let text = try home.file("a.csv", "x,y\n1,2")
        let image = home.url.appending(path: "b.png")
        try Data([0x89, 0x50, 0x4E, 0x47, 0, 1]).write(to: image)

        #expect(store.importProblem(with: text) == nil)
        #expect(store.importProblem(with: image)?.contains("not a text file") == true)
    }
}
