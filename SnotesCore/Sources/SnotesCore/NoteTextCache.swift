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
    private var entries: [URL: (status: FileStatus, text: SearchableText)] = [:]

    func text(of url: URL) -> SearchableText {
        guard let status = FileStatus.of(url) else { return .unavailable }
        guard status.isDownloaded else {
            // Ask for it, so that a later search can look inside.
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            return .notDownloaded
        }
        if let entry = entries[url], entry.status == status { return entry.text }

        guard status.size <= NoteDocument.sizeLimit else { return .unavailable }
        // A failed read is not remembered: it may work next time.
        guard let data = try? NoteFile.read(url) else { return .unavailable }
        let decoded: String? = NoteFormat(fileExtension: url.pathExtension) == .richText
            ? RichText.plainText(from: data)
            : TextFileFormat.decode(data)?.text
        let text = decoded.map { SearchableText.text($0) } ?? .unavailable
        entries[url] = (status, text)
        return text
    }
}
