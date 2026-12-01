import Foundation

/// A version of a file that iCloud could not reconcile with the current one.
struct ConflictVersion {
    let date: Date
    let contents: () throws -> Data
    /// Tells iCloud the version has been dealt with.
    let resolve: () throws -> Void

    /// The unresolved versions iCloud holds for a file.
    static func unresolved(for url: URL) -> [ConflictVersion] {
        (NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []).map { version in
            ConflictVersion(
                date: version.modificationDate ?? Date(),
                contents: { try NoteFile.read(version.url) },
                resolve: {
                    version.isResolved = true
                    // The contents are safe in a conflict copy, so failing to
                    // remove the old version loses nothing.
                    try? version.remove()
                }
            )
        }
    }
}

/// Turns iCloud conflict versions into ordinary notes. Runs away from the main
/// thread, since versions may need downloading, one request at a time so that
/// no version is copied twice.
actor ConflictResolver {
    struct Copy: Equatable, Sendable {
        let original: URL
        let copy: URL
    }

    private let versions: @Sendable (URL) -> [ConflictVersion]

    init(versions: @escaping @Sendable (URL) -> [ConflictVersion] = {
        ConflictVersion.unresolved(for: $0)
    }) {
        self.versions = versions
    }

    /// Adds the favorites of any conflict versions to the current ones, keeping
    /// the current order. Returns true if there was a conflict to deal with.
    ///
    /// Nothing typed is at stake, so no copy is kept: at worst a note that was
    /// removed from the favorites on one Mac comes back.
    func mergeFavorites(in folder: URL) -> Bool {
        let url = FavoritesFile.url(in: folder)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
        else { return false }
        let conflicts = versions(url)
        guard !conflicts.isEmpty else { return false }
        for conflict in conflicts {
            do {
                let other = try FavoritesFile.decode(conflict.contents())
                try FavoritesFile.update(in: folder) { favorites in
                    favorites += other.filter { !favorites.contains($0) }
                }
                try conflict.resolve()
            } catch {
                continue
            }
        }
        return true
    }

    func resolve(_ urls: [URL]) -> [Copy] {
        var copies: [Copy] = []
        for url in urls {
            let conflicts = versions(url)
            guard !conflicts.isEmpty, let current = try? NoteFile.read(url) else { continue }
            var kept: Set<Data> = [current]
            for conflict in conflicts {
                // A version that cannot be copied stays unresolved, to be
                // tried again later.
                do {
                    let data = try conflict.contents()
                    if !kept.contains(data) {
                        let copy = try ConflictCopy.write(data, of: url, date: conflict.date)
                        copies.append(Copy(original: url, copy: copy))
                        kept.insert(data)
                    }
                    try conflict.resolve()
                } catch {
                    continue
                }
            }
        }
        return copies
    }
}
