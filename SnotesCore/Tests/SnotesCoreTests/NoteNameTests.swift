import Foundation
import Testing
@testable import SnotesCore

struct NoteNameTests {
    @Test(arguments: [
        ("Shopping", "Shopping.txt"),
        ("  padded  ", "padded.txt"),
        ("run.sh", "run.sh"),
        ("notes.txt", "notes.txt"),
        ("Plan v1.5", "Plan v1.5.txt"),
        ("e.g. this", "e.g. this.txt"),
        ("archive.7z", "archive.7z"),
        ("trailing.", "trailing..txt"),
        ("a/b: c", "a-b- c.txt"),
        ("two\nlines", "two lines.txt"),
        ("..hidden", "hidden.txt"),
        (" . .x", "x.txt"),
        ("👩‍👩‍👧 family", "👩‍👩‍👧 family.txt"),
    ])
    func makesFilenames(title: String, expected: String) {
        #expect(NoteName.filename(forTitle: title, replacing: "old.txt") == expected)
    }

    @Test(arguments: ["", "   ", ".", "...", " . "])
    func rejectsEmptyTitles(title: String) {
        #expect(NoteName.filename(forTitle: title, replacing: "old.txt") == nil)
    }

    @Test func aMarkdownNoteStaysMarkdown() {
        #expect(NoteName.filename(forTitle: "Plan", replacing: "Old.md") == "Plan.md")
        #expect(NoteName.filename(forTitle: "Plan", replacing: "Old.MD") == "Plan.md")
        #expect(NoteName.filename(forTitle: "Plan.txt", replacing: "Old.md") == "Plan.txt")
    }

    @Test func markdownTitlesLoseTheExtension() {
        #expect(Note.title(forFilename: "Plan.md") == "Plan")
        #expect(NoteFormat(fileExtension: "MD") == .markdown)
    }

    @Test(arguments: [
        ("a.txt", true), ("a.RTF", true), ("a.md", true),
        ("aa.go", false), ("data.csv", false), ("Makefile", false),
    ])
    func onlyTheAppsOwnKindsConvert(filename: String, expected: Bool) {
        let note = Note(url: URL(filePath: "/notes/\(filename)"), format: .plainText, modified: .now)
        #expect(note.canConvert == expected)
    }

    @Test func aFileWithoutAnExtensionStaysWithoutOne() {
        #expect(NoteName.filename(forTitle: "GNUmakefile", replacing: "Makefile") == "GNUmakefile")
        #expect(NoteName.filename(forTitle: "build.mk", replacing: "Makefile") == "build.mk")
    }

    @Test func shortensLongTitlesButKeepsTheExtension() throws {
        let long = String(repeating: "é", count: 300)
        let name = try #require(NoteName.filename(forTitle: long + ".js", replacing: "old.txt"))

        #expect(name.utf8.count <= NoteName.byteLimit)
        #expect(name.hasSuffix("é.js"))
    }

    @Test(arguments: [
        ("new.txt", [], "new.txt"),
        ("a.txt", ["A.TXT"], "a 2.txt"),
        ("a.txt", ["a"], "a 2.txt"),
        ("a.txt", ["a.txt", "a 2.txt"], "a 3.txt"),
        ("a.js", ["a.js"], "a 2.js"),
        ("a.js", ["a.js.txt"], "a 2.js"),
        ("a.js", ["a.py", "a.txt"], "a.js"),
        ("Makefile", ["makefile"], "Makefile 2"),
    ])
    func avoidsNamesInUse(wanted: String, others: [String], expected: String) {
        #expect(NoteName.unused(wanted, among: others) == expected)
    }
}
