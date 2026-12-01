import Foundation

/// How a note is stored. Format-specific behaviour belongs here.
public enum NoteFormat: CaseIterable, Sendable {
    case plainText

    public var fileExtension: String {
        switch self {
        case .plainText: "txt"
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
/// extension for `.txt` files.
public struct Note: Identifiable, Hashable, Sendable {
    public let url: URL
    public let format: NoteFormat
    public let modified: Date

    public let title: String

    /// The filename, which is unique within the notes folder.
    public var id: String { url.lastPathComponent }

    /// - Parameter title: overrides the title derived from the filename.
    public init(url: URL, format: NoteFormat, modified: Date, title: String? = nil) {
        self.url = url
        self.format = format
        self.modified = modified
        self.title = title ?? Self.title(forFilename: url.lastPathComponent)
    }

    public static func title(forFilename filename: String) -> String {
        let name = filename as NSString
        return name.pathExtension.lowercased() == "txt" ? name.deletingPathExtension : filename
    }
}
