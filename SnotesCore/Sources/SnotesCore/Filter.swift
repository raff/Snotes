import Foundation

/// A named shell command that text can be run through.
public struct Filter: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    public var command: String
    /// Whether a Markdown note may run it just by being shown. Optional, so
    /// that filters saved before there was such a thing can still be read.
    public var inPreview: Bool?

    public init(name: String, command: String) {
        self.name = name
        self.command = command
    }

    /// The filter a note's ```` ```!name ```` block runs, if allowed to.
    public static func forPreview(named name: String, in filters: [Filter]) -> Filter? {
        filters.first { $0.inPreview == true && $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    public static let defaults = [
        Filter(name: "Sort Lines", command: "sort"),
        Filter(name: "Sort Unique Lines", command: "sort -u"),
        Filter(name: "Format JSON", command: "jq ."),
    ]
}

public struct FilterError: LocalizedError, Equatable {
    public let errorDescription: String?
    init(_ description: String) { errorDescription = description }
}

public enum FilterRunner {
    /// The output of `command`, run by `/bin/sh` with `input` as its input. A
    /// newline the command adds at the end is dropped if the input had none.
    public static func run(
        _ command: String,
        on input: String,
        path: String,
        timeout: TimeInterval = 10,
        limit: Int = 20 << 20
    ) async throws -> String {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = path
        // An app has no locale, without which some tools mangle non-ASCII text.
        if environment["LANG"] == nil, environment["LC_ALL"] == nil {
            environment["LC_CTYPE"] = "en_US.UTF-8"
        }
        let result = try await launch(
            "/bin/sh", ["-c", command],
            input: Data(input.utf8), environment: environment, timeout: timeout, limit: limit
        )
        guard result.status == 0 else {
            let message = String(decoding: result.errors.prefix(1000), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw FilterError(message.isEmpty ? "The command failed with status \(result.status)." : message)
        }
        guard var output = String(data: result.output, encoding: .utf8) else {
            throw FilterError("The output is not text.")
        }
        if !input.hasSuffix("\n"), output.hasSuffix("\n") { output.removeLast() }
        return output
    }

    /// The `PATH` of the user's shell, as a terminal would have it. An app
    /// started from the Finder has only the system's. Takes as long as the
    /// shell takes to start.
    public static func shellPath() async -> String {
        let environment = ProcessInfo.processInfo.environment
        let result = try? await launch(
            environment["SHELL"] ?? "/bin/zsh",
            // Login and interactive, so that .zshrc and the like are read.
            ["-l", "-i", "-c", "echo \(marker); /usr/bin/env"],
            input: Data(), environment: environment, timeout: 15, limit: 1 << 20
        )
        return result.flatMap { path(in: String(decoding: $0.output, as: UTF8.self)) }
            ?? "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin")
    }

    private static let marker = "__SNOTES_ENVIRONMENT__"

    /// `PATH` from what follows the marker, past anything the shell's startup
    /// files printed.
    static func path(in output: String) -> String? {
        guard let start = output.range(of: marker, options: .backwards) else { return nil }
        return output[start.upperBound...]
            .split(separator: "\n")
            .first { $0.hasPrefix("PATH=") }
            .map { String($0.dropFirst(5)) }
    }

    private struct Result: Sendable {
        let status: Int32
        let output: Data
        let errors: Data
    }

    private static func launch(
        _ program: String,
        _ arguments: [String],
        input: Data,
        environment: [String: String],
        timeout: TimeInterval,
        limit: Int
    ) async throws -> Result {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Swift.Result {
                    try wait(program, arguments, input, environment, timeout, limit)
                })
            }
        }
    }

    private static func wait(
        _ program: String,
        _ arguments: [String],
        _ input: Data,
        _ environment: [String: String],
        _ timeout: TimeInterval,
        _ limit: Int
    ) throws -> Result {
        // Files rather than pipes, which can deadlock, and which a command left
        // running in the background would hold open.
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: "filter-\(UUID().uuidString)")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        let urls = ["in", "out", "err"].map { folder.appending(path: $0) }
        try input.write(to: urls[0])
        for url in urls.dropFirst() { try Data().write(to: url) }

        let process = Process()
        process.executableURL = URL(filePath: program)
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = folder
        process.standardInput = try FileHandle(forReadingFrom: urls[0])
        process.standardOutput = try FileHandle(forWritingTo: urls[1])
        process.standardError = try FileHandle(forWritingTo: urls[2])
        try process.run()

        func size(_ url: URL) -> Int {
            (try? files.attributesOfItem(atPath: url.path(percentEncoded: false))[.size] as? Int) ?? 0
        }
        let deadline = Date(timeIntervalSinceNow: timeout)
        while process.isRunning {
            let tooBig = size(urls[1]) + size(urls[2]) > limit
            if tooBig || Date() > deadline {
                // The whole group, for the rest of a pipeline.
                kill(-process.processIdentifier, SIGKILL)
                kill(process.processIdentifier, SIGKILL)
                process.waitUntilExit()
                throw FilterError(tooBig
                    ? "The command produced too much output."
                    : "The command took longer than \(Int(timeout.rounded(.up))) seconds.")
            }
            usleep(10_000)
        }
        guard size(urls[1]) <= limit else { throw FilterError("The command produced too much output.") }
        return Result(
            status: process.terminationStatus,
            output: try Data(contentsOf: urls[1]),
            errors: try Data(contentsOf: urls[2])
        )
    }
}
