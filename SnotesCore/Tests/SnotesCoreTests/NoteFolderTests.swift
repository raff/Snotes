import Foundation
import Testing
@testable import SnotesCore

struct NoteFolderTests {
    @Test func listsNotesInFinderOrder() throws {
        let folder = try TemporaryDirectory()
        for name in ["Untitled 10.txt", "Untitled 9.txt", "apples.txt", "Bananas.TXT"] {
            try folder.file(name)
        }

        let titles = try NoteFolder.notes(in: folder.url).map(\.title)

        #expect(titles == ["apples", "Bananas", "Untitled 9", "Untitled 10"])
    }

    @Test func listsAnyExtensionAndOmitsOnlyKnownOnesFromTitles() throws {
        let folder = try TemporaryDirectory()
        for name in ["plain.txt", "overrides.js", "readme.md", "Makefile", "data.txt.bak"] {
            try folder.file(name)
        }

        let titles = try NoteFolder.notes(in: folder.url).map(\.title)

        #expect(titles == ["data.txt.bak", "Makefile", "overrides.js", "plain", "readme"])
    }

    @Test func keepsTxtWhenTheShortTitleIsAnotherFile() throws {
        let folder = try TemporaryDirectory()
        try folder.file("todo")
        try folder.file("todo.txt")

        #expect(try NoteFolder.notes(in: folder.url).map(\.title) == ["todo", "todo.txt"])
    }

    @Test func ignoresHiddenFilesAndFolders() throws {
        let folder = try TemporaryDirectory()
        try folder.file("kept.txt")
        try folder.file(".hidden.txt")
        try folder.file(".DS_Store")
        try folder.directory("folder.txt")

        #expect(try NoteFolder.notes(in: folder.url).map(\.title) == ["kept"])
    }

    @Test func keepsDotsInTitles() throws {
        let folder = try TemporaryDirectory()
        try folder.file("release 1.2 notes.txt")

        #expect(try NoteFolder.notes(in: folder.url).map(\.title) == ["release 1.2 notes"])
    }

    @Test func throwsForAMissingFolder() throws {
        let folder = try TemporaryDirectory()

        #expect(throws: (any Error).self) {
            try NoteFolder.notes(in: folder.url.appending(path: "nope"))
        }
    }
}
