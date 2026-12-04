import Foundation

/// The colors saved at the bottom of the system's color picker, which every
/// app that has the picker shares. There is no API for them, so the file that
/// macOS keeps them in is copied whole.
public enum ColorSwatches {
    public static var file: URL {
        .homeDirectory.appending(path: "Library/Colors/NSColorPanelSwatches.plist")
    }

    /// The layout of the file that is known to work.
    private static let version = 6

    /// Nil if there are none, or they are kept in some other way.
    public static func read(from file: URL = file) -> Data? {
        (try? Data(contentsOf: file)).flatMap { isRecognized($0) ? $0 : nil }
    }

    public static func isRecognized(_ data: Data) -> Bool {
        let list = try? PropertyListSerialization.propertyList(from: data, format: nil)
        let top = (list as? [String: Any])?["$top"] as? [String: Any]
        return top?["NSSwatchFileVersion"] as? Int == version
    }

    /// Replaces them all. An app that is already running keeps the ones it has
    /// read.
    public static func write(_ data: Data, to file: URL = file) throws {
        guard isRecognized(data) else { throw CocoaError(.fileReadUnknown) }
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: file, options: .atomic)
    }
}
