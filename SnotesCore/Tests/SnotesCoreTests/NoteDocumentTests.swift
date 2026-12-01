import Foundation
import Testing
@testable import SnotesCore

@MainActor
struct NoteDocumentTests {
    private let folder: TemporaryDirectory

    init() throws {
        folder = try TemporaryDirectory()
    }

    private func text(of name: String) throws -> String {
        try String(contentsOf: folder.url.appending(path: name), encoding: .utf8)
    }

    private func filenames() throws -> [String] {
        try FileManager.default
            .contentsOfDirectory(atPath: folder.url.path(percentEncoded: false))
            .sorted()
    }

    @Test func savesEdits() throws {
        let document = NoteDocument(url: try folder.file("a.txt", "old"))
        #expect(document.text == "old")

        document.textDidChange { "new" }
        #expect(document.isDirty)

        #expect(document.save())
        #expect(!document.isDirty)
        #expect(document.text == "new")
        #expect(try text(of: "a.txt") == "new")
    }

    @Test func savesByItselfAfterAPause() async throws {
        let schedule = SaveSchedule(idle: .milliseconds(20), maximum: .milliseconds(100))
        let document = NoteDocument(url: try folder.file("a.txt"), schedule: schedule)

        document.textDidChange { "typed" }
        let limit = ContinuousClock.now + .seconds(5)
        while document.isDirty, ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(try text(of: "a.txt") == "typed")
    }

    @Test func keepsFilePermissions() throws {
        let url = try folder.file("run.sh", "echo 1")
        let path = url.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        let document = NoteDocument(url: url)

        document.textDidChange { "echo 2" }
        document.save()

        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        #expect(attributes[.posixPermissions] as? Int == 0o755)
    }

    @Test func aChangeElsewhereBecomesAConflictCopy() throws {
        let url = try folder.file("script.js", "base")
        var created = 0
        let date = try Date("2026-11-30T12:00:00Z", strategy: .iso8601)
        let document = NoteDocument(url: url, now: { date }, didCreateFile: { created += 1 })

        document.textDidChange { "mine" }
        try folder.file("script.js", "theirs")
        #expect(document.save())

        let copy = try #require(document.conflict?.copyName)
        #expect(document.conflict?.origin == .thisMac)
        #expect(copy.wholeMatch(of: /script \(conflict 2026-\d\d-\d\d \d{4}\)\.js/) != nil)
        #expect(try text(of: copy) == "mine")
        #expect(try text(of: "script.js") == "theirs")
        #expect(document.text == "theirs")
        #expect(!document.isDirty)
        #expect(created == 1)
    }

    @Test func conflictCopiesNeverOverwriteEachOther() throws {
        let url = try folder.file("a.txt", "base")
        let document = NoteDocument(url: url, now: { Date(timeIntervalSince1970: 0) })

        for round in 1...2 {
            document.textDidChange { "mine \(round)" }
            try folder.file("a.txt", "theirs \(round)")
            document.save()
        }

        let copies = try filenames().filter { $0.contains("conflict") }
        #expect(copies.count == 2)
        #expect(try Set(copies.map { try text(of: $0) }) == ["mine 1", "mine 2"])
    }

    @Test func theSameChangeElsewhereIsNotAConflict() throws {
        let document = NoteDocument(url: try folder.file("a.txt", "base"))

        document.textDidChange { "same" }
        try folder.file("a.txt", "same")
        document.save()

        #expect(document.conflict == nil)
        #expect(try filenames() == ["a.txt"])
    }

    @Test func aDeletedFileWithEditsIsRecreated() throws {
        let url = try folder.file("a.txt", "base")
        let document = NoteDocument(url: url)

        document.textDidChange { "mine" }
        try FileManager.default.removeItem(at: url)
        document.save()

        #expect(try text(of: "a.txt") == "mine")
    }

    @Test func reloadsOnlyWhenThereAreNoEdits() throws {
        let document = NoteDocument(url: try folder.file("a.txt", "base"))
        let revision = document.revision

        document.reloadIfClean()
        #expect(document.revision == revision)

        try folder.file("a.txt", "changed")
        document.reloadIfClean()
        #expect(document.text == "changed")
        #expect(document.revision == revision + 1)

        document.textDidChange { "mine" }
        try folder.file("a.txt", "changed again")
        document.reloadIfClean()
        #expect(document.text == "mine")
    }

    @Test func aFailedSaveKeepsTheTextAndCanBeRetried() throws {
        let directory = try folder.directory("locked")
        let document = NoteDocument(url: try folder.file("locked/a.txt", "old"))
        let path = directory.path(percentEncoded: false)
        let setMode = { (mode: Int) in
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: path)
        }

        try setMode(0o500)
        document.textDidChange { "new" }
        let saved = document.save()
        try setMode(0o700)

        #expect(!saved)
        #expect(document.isDirty)
        #expect(document.saveError != nil)
        #expect(document.text == "new")

        #expect(document.save())
        #expect(document.saveError == nil)
        #expect(try text(of: "locked/a.txt") == "new")
    }

    @Test func nonTextFilesAreNeverWritten() throws {
        let url = folder.url.appending(path: "image.png")
        let bytes = Data([0x89, 0x50, 0x00, 0x01])
        try bytes.write(to: url)
        let document = NoteDocument(url: url)

        document.textDidChange { "oops" }
        document.save()

        #expect(document.content != .text)
        #expect(!document.isDirty)
        #expect(try Data(contentsOf: url) == bytes)
    }
}

struct SaveScheduleTests {
    @Test func waitsForAPauseButNotForever() {
        var schedule = SaveSchedule(idle: .seconds(1), maximum: .seconds(5))
        let start = ContinuousClock.now

        #expect(schedule.deadline(afterEditAt: start) == start + .seconds(1))
        #expect(schedule.deadline(afterEditAt: start + .seconds(3)) == start + .seconds(4))
        #expect(schedule.deadline(afterEditAt: start + .milliseconds(4500)) == start + .seconds(5))

        schedule.reset()
        let later = start + .seconds(60)
        #expect(schedule.deadline(afterEditAt: later) == later + .seconds(1))
    }
}

@MainActor
struct CreationDateTests {
    @Test func savingKeepsTheDateTheNoteWasCreated() throws {
        let folder = try TemporaryDirectory()
        let url = try folder.file("a.txt", "old")
        let long_ago = Date(timeIntervalSince1970: 1_000_000)
        try FileManager.default.setAttributes(
            [.creationDate: long_ago, .modificationDate: long_ago],
            ofItemAtPath: url.path
        )
        let document = NoteDocument(url: url)

        document.textDidChange { "new" }
        #expect(document.save())

        let values = try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.creationDateKey])
        #expect(values.creationDate == long_ago)
        #expect(try String(contentsOf: url, encoding: .utf8) == "new")
    }
}
