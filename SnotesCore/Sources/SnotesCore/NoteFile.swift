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

    /// Replaces the contents of a file all at once, so that it is never seen
    /// half written. That makes a new file, so the date it was created is put
    /// back; otherwise every save would reset it.
    static func writeKeepingCreationDate(_ data: Data, to url: URL) throws {
        let created = try? URL(fileURLWithPath: url.path(percentEncoded: false))
            .resourceValues(forKeys: [.creationDateKey]).creationDate
        try data.write(to: url, options: .atomic)
        if let created {
            try? FileManager.default.setAttributes(
                [.creationDate: created],
                ofItemAtPath: url.path(percentEncoded: false)
            )
        }
    }

    /// Writes a new file, failing if one already exists.
    static func create(_ url: URL, containing data: Data) throws {
        try update(url) { try data.write(to: $0, options: .withoutOverwriting) }
    }

    /// Replaces a file without reading it, so that an evicted file is not
    /// downloaded first.
    static func replace(_ url: URL, with data: Data) throws {
        var coordinationError: NSError?
        var result: Result<Void, any Error>?
        NSFileCoordinator().coordinate(
            writingItemAt: url,
            options: .forReplacing,
            error: &coordinationError
        ) { url in
            result = Result { try writeKeepingCreationDate(data, to: url) }
        }
        try unwrap(result, coordinationError)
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

    /// Renames a file, failing if another file has the new name.
    static func move(_ source: URL, to destination: URL) throws {
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var result: Result<Void, any Error>?
        coordinator.coordinate(
            writingItemAt: source,
            options: .forMoving,
            writingItemAt: destination,
            options: .forReplacing,
            error: &coordinationError
        ) { from, to in
            result = Result {
                try FileManager.default.moveItem(at: from, to: to)
                coordinator.item(at: from, didMoveTo: to)
            }
        }
        try unwrap(result, coordinationError)
    }

    /// Gives `body` exclusive access to remove a file.
    static func remove(_ url: URL, using body: (URL) throws -> Void) throws {
        var coordinationError: NSError?
        var result: Result<Void, any Error>?
        NSFileCoordinator().coordinate(
            writingItemAt: url,
            options: .forDeleting,
            error: &coordinationError
        ) { url in
            result = Result { try body(url) }
        }
        try unwrap(result, coordinationError)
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
