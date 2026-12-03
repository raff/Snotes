import Foundation

/// How a note is stored. Format-specific behaviour belongs here.
public enum NoteFormat: CaseIterable, Sendable {
    case plainText
    /// RTF. Only the text is understood here; the editor handles the rest.
    case richText
    /// Markdown: plain text in a `.md` file.
    case markdown

    public var fileExtension: String {
        switch self {
        case .plainText: "txt"
        case .richText: "rtf"
        case .markdown: "md"
        }
    }

    /// Any file is treated as plain text unless a richer format claims its
    /// extension.
    public init(fileExtension: String) {
        let wanted = fileExtension.lowercased()
        self = Self.allCases.first { $0.fileExtension == wanted } ?? .plainText
    }
}

/// One note, backed by one file. The title is the filename, without the
/// extension for `.txt`, `.rtf` and `.md` files.
public struct Note: Identifiable, Hashable, Sendable {
    public let url: URL
    public let format: NoteFormat
    public let modified: Date
    /// When the file was made; unknown (the distant past) if the file system
    /// does not say.
    public let created: Date

    public let title: String

    /// Only `.txt`, `.rtf` and `.md` files change format. Any other extension
    /// says what the file is, which converting would lose.
    public var canConvert: Bool { Self.hasFormatExtension(url.lastPathComponent) }

    /// The filename, which is unique within the notes folder.
    public var id: String { url.lastPathComponent }

    /// - Parameter title: overrides the title derived from the filename.
    public init(
        url: URL,
        format: NoteFormat,
        modified: Date,
        created: Date = .distantPast,
        title: String? = nil
    ) {
        self.url = url
        self.format = format
        self.modified = modified
        self.created = created
        self.title = title ?? Self.title(forFilename: url.lastPathComponent)
    }

    public static func title(forFilename filename: String) -> String {
        hasFormatExtension(filename) ? (filename as NSString).deletingPathExtension : filename
    }

    private static func hasFormatExtension(_ filename: String) -> Bool {
        let wanted = (filename as NSString).pathExtension.lowercased()
        return NoteFormat.allCases.contains { $0.fileExtension == wanted }
    }
}

/// How the notes that are not favorites are ordered.
public enum NoteSort: String, CaseIterable, Identifiable, Sendable {
    /// By title, with Finder-style numbers: "Untitled 9" before "Untitled 10".
    case title
    /// The most recently changed first.
    case modified
    /// The most recently made first.
    case created

    public var id: Self { self }

    public var name: String {
        switch self {
        case .title: "Title"
        case .modified: "Date Modified"
        case .created: "Date Created"
        }
    }

    func areInOrder(_ a: Note, _ b: Note) -> Bool {
        switch self {
        case .title: break
        case .modified where a.modified != b.modified: return a.modified > b.modified
        case .created where a.created != b.created: return a.created > b.created
        default: break
        }
        // Notes that tie are in title order.
        switch a.title.localizedStandardCompare(b.title) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return a.url.lastPathComponent < b.url.lastPathComponent
        }
    }
}
