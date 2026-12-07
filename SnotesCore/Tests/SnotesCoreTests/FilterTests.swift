import Foundation
import Testing

@testable import SnotesCore

struct FilterTests {
    private func run(_ command: String, on input: String, timeout: TimeInterval = 10, limit: Int = 1 << 24) async throws -> String {
        try await FilterRunner.run(command, on: input, path: "/usr/bin:/bin", timeout: timeout, limit: limit)
    }

    @Test func onlyAllowedFiltersRunInThePreview() throws {
        var allowed = Filter(name: "Draw", command: "cat")
        allowed.inPreview = true
        let filters = [Filter(name: "Shell", command: "sh"), allowed]
        #expect(Filter.forPreview(named: "draw", in: filters) == allowed)
        #expect(Filter.forPreview(named: "Shell", in: filters) == nil)
        // Saved before filters could be allowed.
        let old = #"{"id":"\#(UUID().uuidString)","name":"a","command":"b"}"#
        #expect(try JSONDecoder().decode(Filter.self, from: Data(old.utf8)).inPreview == nil)
    }

    @Test func runsPipelines() async throws {
        #expect(try await run("sort | uniq -c | wc -l", on: "b\na\nb\n").trimmingCharacters(in: .whitespaces) == "2\n")
    }

    @Test func keepsTheEndAsItWas() async throws {
        #expect(try await run("sort", on: "b\na") == "a\nb")
        #expect(try await run("sort", on: "b\na\n") == "a\nb\n")
    }

    @Test func handlesMoreThanAPipeHolds() async throws {
        let text = String(repeating: "é line\n", count: 100_000)
        #expect(try await run("cat", on: text) == text)
    }

    @Test func reportsWhatTheCommandSaid() async {
        await #expect(throws: FilterError("oops")) { try await run("echo oops >&2; exit 3", on: "") }
    }

    @Test func stopsEveryPartOfASlowCommand() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        await #expect(throws: FilterError.self) {
            try await run("(sleep 1; touch '\(file.path)') | cat", on: "", timeout: 0.2)
        }
        try await Task.sleep(for: .seconds(1.5))
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func stopsEndlessOutput() async {
        await #expect(throws: FilterError("The command produced too much output.")) {
            try await run("yes", on: "", limit: 1000)
        }
    }

    @Test func findsThePathPastStartupNoise() {
        let output = "PATH=/wrong\nhello__SNOTES_ENVIRONMENT__\nHOME=/h\nPATH=/a:/b\n"
        #expect(FilterRunner.path(in: output) == "/a:/b")
        #expect(FilterRunner.path(in: "PATH=/wrong\n") == nil)
    }
}
