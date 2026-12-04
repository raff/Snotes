import Foundation

/// A copy of one Mac's settings, kept in the notes folder when the user asks.
///
/// Nothing reads it by itself: settings stay per Mac until they are imported.
public struct SettingsFile: Codable, Equatable, Sendable {
    public static let name = ".snotes-settings.json"
    private static let version = 1

    /// A setting, as JSON holds it.
    public enum Value: Codable, Equatable, Sendable {
        case flag(Bool)
        case number(Double)
        case text(String)

        public init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let flag = try? container.decode(Bool.self) {
                self = .flag(flag)
            } else if let number = try? container.decode(Double.self) {
                self = .number(number)
            } else {
                self = .text(try container.decode(String.self))
            }
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .flag(let flag): try container.encode(flag)
            case .number(let number): try container.encode(number)
            case .text(let text): try container.encode(text)
            }
        }
    }

    private var version = Self.version
    public let exported: Date
    /// The name of the Mac they came from.
    public let computer: String
    /// Only those that had been changed; the rest were at their defaults.
    public let settings: [String: Value]
    public let filters: [Filter]
    /// The color picker's saved colors, as `ColorSwatches` reads them.
    public let swatches: Data?

    public init(
        exported: Date,
        computer: String,
        settings: [String: Value],
        filters: [Filter],
        swatches: Data? = nil
    ) {
        self.exported = exported
        self.computer = computer
        self.settings = settings
        self.filters = filters
        self.swatches = swatches
    }

    private static func url(in folder: URL) -> URL {
        folder.appending(path: name)
    }

    public static func exists(in folder: URL) -> Bool {
        FileStatus.of(url(in: folder)) != nil
    }

    /// Nil if nothing has been exported to the folder. Downloads the file first
    /// if it is only in iCloud. Throws for anything this version did not write.
    public static func read(in folder: URL) async throws -> SettingsFile? {
        guard exists(in: folder) else { return nil }
        let data = try await FileSystem.live.download(url(in: folder))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(SettingsFile.self, from: data)
        guard file.version == version else { throw CocoaError(.fileReadUnknown) }
        return file
    }

    /// Replaces whatever was exported before.
    public func write(in folder: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try NoteFile.replace(Self.url(in: folder), with: encoder.encode(self))
    }
}
