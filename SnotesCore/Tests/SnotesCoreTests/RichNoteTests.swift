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
