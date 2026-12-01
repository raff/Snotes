import Foundation

public enum NoteFolder {
    /// The notes directly inside `folder`, in Finder-style title order.
    /// Every file counts, whatever its extension; hidden files and subfolders
    /// are ignored.
    public static func notes(in folder: URL) throws -> [Note] {
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey, .contentModificationDateKey, .creationDateKey,
        ]
        let urls = try FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        )
        let files = urls.compactMap { url -> (url: URL, modified: Date, created: Date)? in
            // A file can vanish between listing and inspection.
            guard let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true
            else { return nil }
            return (
                url,
                values.contentModificationDate ?? .distantPast,
                values.creationDate ?? .distantPast
            )
        }
        let filenames = Set(files.map { $0.url.lastPathComponent })
        let notes = files.map { file in
            // "todo.txt" next to a file called "todo" keeps its extension, so
            // that no two notes share a title.
            let filename = file.url.lastPathComponent
            let short = Note.title(forFilename: filename)
            let clashes = short != filename && filenames.contains(short)
            return Note(
                url: file.url,
                format: NoteFormat(fileExtension: file.url.pathExtension),
                modified: file.modified,
                created: file.created,
                title: clashes ? filename : short
            )
        }
        return notes.sorted {
            switch $0.title.localizedStandardCompare($1.title) {
            case .orderedAscending: true
            case .orderedDescending: false
            case .orderedSame: $0.url.lastPathComponent < $1.url.lastPathComponent
            }
        }
    }
}
