import Foundation

/// Decides which folder holds the notes.
public struct FolderLocator: Sendable {
    public enum Resolution: Equatable, Sendable {
        case ready(URL)
        /// A previously chosen folder is gone. Never replaced silently.
        case missing(URL)
        /// iCloud Drive is unavailable on first launch; the user must agree
        /// to the local folder.
        case needsLocalFolder(URL)
    }

    public let iCloudDriveRoot: URL
    public let localFolder: URL

    public var iCloudFolder: URL {
        iCloudDriveRoot.appending(path: "Snotes", directoryHint: .isDirectory)
    }

    public init(homeDirectory: URL = .homeDirectory) {
        iCloudDriveRoot = homeDirectory.appending(
            path: "Library/Mobile Documents/com~apple~CloudDocs",
            directoryHint: .isDirectory
        )
        localFolder = homeDirectory.appending(
            path: "Documents/Snotes",
            directoryHint: .isDirectory
        )
    }

    /// - Parameter savedPath: the folder used previously, or nil on first launch.
    public func resolve(savedPath: String?) throws -> Resolution {
        if let savedPath {
            let url = URL(filePath: savedPath, directoryHint: .isDirectory)
            return Self.isDirectory(url) ? .ready(url) : .missing(url)
        }
        guard Self.isDirectory(iCloudDriveRoot) else {
            return .needsLocalFolder(localFolder)
        }
        try FileManager.default.createDirectory(at: iCloudFolder, withIntermediateDirectories: true)
        return .ready(iCloudFolder)
    }

    static func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(
            atPath: url.path(percentEncoded: false),
            isDirectory: &isDirectory
        )
        return exists && isDirectory.boolValue
    }
}
