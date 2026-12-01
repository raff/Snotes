import Foundation

/// The searchable text of a note's file.
enum SearchableText: Equatable, Sendable {
    case text(String)
    /// The file is in iCloud only. Reading it would mean waiting for it.
    case notDownloaded
    /// Not a text file, too large, or unreadable.
    case unavailable
}

/// Reads note files away from the main thread, and remembers their text until
/// they change.
actor NoteTextCache {
    private struct Stamp: Equatable {
        let seconds: Int
        let nanoseconds: Int
        let size: Int64
    }

    private var entries: [URL: (stamp: Stamp, text: SearchableText)] = [:]

    func text(of url: URL) -> SearchableText {
        var info = stat()
        guard stat(url.path(percentEncoded: false), &info) == 0 else { return .unavailable }

        // SF_DATALESS: the contents have been evicted from this Mac.
        if info.st_flags & 0x4000_0000 != 0 {
            // Ask for it, so that a later search can look inside.
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            return .notDownloaded
        }
        let stamp = Stamp(
            seconds: info.st_mtimespec.tv_sec,
            nanoseconds: info.st_mtimespec.tv_nsec,
            size: info.st_size
        )
        if let entry = entries[url], entry.stamp == stamp { return entry.text }

        guard info.st_size <= NoteDocument.sizeLimit else { return .unavailable }
        // A failed read is not remembered: it may work next time.
        guard let data = try? NoteFile.read(url) else { return .unavailable }
        let text = TextFileFormat.decode(data).map { SearchableText.text($0.text) } ?? .unavailable
        entries[url] = (stamp, text)
        return text
    }
}
