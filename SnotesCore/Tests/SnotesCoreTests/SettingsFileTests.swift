import Foundation
import Testing

@testable import SnotesCore

struct SettingsFileTests {
    private let settings = SettingsFile(
        // JSON keeps whole seconds.
        exported: Date(timeIntervalSince1970: 1_800_000_000),
        computer: "Test Mac",
        settings: ["flag": .flag(true), "one": .number(1), "size": .number(13.5), "theme": .text("dark")],
        filters: [Filter(name: "Sort", command: "sort")],
        swatches: Data([0, 1, 255])
    )

    @Test func readsWhatItWrote() async throws {
        let folder = try TemporaryDirectory()
        #expect(try await SettingsFile.read(in: folder.url) == nil)
        try settings.write(in: folder.url)
        #expect(try await SettingsFile.read(in: folder.url) == settings)
        // Again, over the first.
        try settings.write(in: folder.url)
        #expect(try await SettingsFile.read(in: folder.url) == settings)
    }

    @Test func isNotListedAsANote() throws {
        let folder = try TemporaryDirectory()
        try settings.write(in: folder.url)
        #expect(try NoteFolder.notes(in: folder.url).isEmpty)
    }

    @Test func refusesAnotherVersion() async throws {
        let folder = try TemporaryDirectory()
        try settings.write(in: folder.url)
        let url = folder.url.appending(path: SettingsFile.name)
        let text = try String(contentsOf: url, encoding: .utf8)
            .replacingOccurrences(of: "\"version\" : 1", with: "\"version\" : 2")
        try folder.file(SettingsFile.name, text)
        await #expect(throws: (any Error).self) { try await SettingsFile.read(in: folder.url) }
    }

    @Test(arguments: [
        ("sort -u", ["sort"]),
        ("sort | uniq -c|wc -l", ["sort", "uniq", "wc"]),
        ("LC_ALL=C sort; jq . && cat", ["sort", "jq", "cat"]),
        ("grep 'a|b' \"x;y\"", ["grep"]),
        ("cat 2>/dev/null >out | tr a b 2>&1", ["cat", "tr"]),
        ("<in sort", ["sort"]),
        ("if true; then rev; fi", ["true", "rev"]),
        ("for f in a b; do echo $f; done", ["echo"]),
        ("$EDITOR x | \"$HOME/bin/x\" | ~/bin/y", ["~/bin/y"]),
        ("(cd /tmp && ls) # then rm", ["cd", "ls"]),
        ("echo $(date)", ["echo", "date"]),
        ("python3 <<EOF\nprint(1)\nEOF", ["python3"]),
        ("", []),
    ])
    func findsProgramNames(command: String, expected: [String]) {
        #expect(FilterRunner.programs(in: command) == expected)
    }

    @Test func findsMissingPrograms() async throws {
        let missing = try await FilterRunner.missingPrograms(
            in: ["sort | no-such-program-here", "cd /; [ -d . ] && /no/such/file"],
            path: "/usr/bin:/bin"
        )
        #expect(missing == ["no-such-program-here", "/no/such/file"])
    }
}
