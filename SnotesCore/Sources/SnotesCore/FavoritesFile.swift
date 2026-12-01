import Foundation

/// The favorite notes of a folder, by filename and in the user's order.
///
/// They are kept in a hidden file in the folder, so that iCloud carries them
/// between Macs. It is the only thing there besides the notes.
enum FavoritesFile {
    static let name = ".snotes.json"
    private static let version = 1

    private struct Contents: Codable {
        var version: Int
        var favorites: [String]
    }

    static func url(in folder: URL) -> URL {
        folder.appending(path: name)
    }

    /// Throws for anything this version did not write, so that it is not
    /// overwritten.
    static func decode(_ data: Data) throws -> [String] {
        if data.isEmpty { return [] }
        let contents = try JSONDecoder().decode(Contents.self, from: data)
        guard contents.version == version else { throw CocoaError(.fileReadUnknown) }
        var seen: Set<String> = []
        return contents.favorites.filter { seen.insert($0).inserted }
    }

    static func encode(_ favorites: [String]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Contents(version: version, favorites: favorites))
    }

    /// Applies `change` to the favorites on disk, which may be newer than those
    /// last read, and returns the result. Nothing is written if nothing changes.
    @discardableResult
    static func update(in folder: URL, _ change: (inout [String]) -> Void) throws -> [String] {
        try NoteFile.update(url(in: folder)) { target in
            let old = try NoteFile.contentsIfPresent(target).map(decode) ?? []
            var new = old
            change(&new)
            if new != old {
                try encode(new).write(to: target, options: .atomic)
            }
            return new
        }
    }
}
