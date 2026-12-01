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
