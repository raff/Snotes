import Foundation

/// File access coordinated with iCloud and other file presenters.
enum NoteFile {
    static func read(_ url: URL) throws -> Data {
        var coordinationError: NSError?
        var result: Result<Data, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, error: &coordinationError) { url in
            result = Result { try Data(contentsOf: url) }
        }
        return try unwrap(result, coordinationError)
    }

    /// Writes a new file, failing if one already exists.
    static func create(_ url: URL, containing data: Data) throws {
        try update(url) { try data.write(to: $0, options: .withoutOverwriting) }
    }

    /// Gives `body` exclusive access to read and then replace a file.
    static func update<T>(_ url: URL, _ body: (URL) throws -> T) throws -> T {
        var coordinationError: NSError?
        var result: Result<T, any Error>?
        NSFileCoordinator().coordinate(
            writingItemAt: url,
            options: .forMerging,
            error: &coordinationError
        ) { url in
            result = Result { try body(url) }
        }
        return try unwrap(result, coordinationError)
    }

    /// The file's contents, or nil if there is no file.
    static func contentsIfPresent(_ url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    private static func unwrap<T>(
        _ result: Result<T, any Error>?,
        _ coordinationError: NSError?
    ) throws -> T {
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }
}
