import Foundation

/// What is known about a file without reading it.
struct FileStatus: Equatable, Sendable {
    /// Together these identify a file, whatever it is called.
    let device: Int64
    let inode: UInt64
    let size: Int64
    let modifiedSeconds: Int
    let modifiedNanoseconds: Int
    /// False when the contents are in iCloud only.
    var isDownloaded = true

    func isSameFile(as other: FileStatus) -> Bool {
        device == other.device && inode == other.inode
    }

    /// True if the contents appear untouched since `other` was taken.
    func hasSameContents(as other: FileStatus) -> Bool {
        size == other.size
            && modifiedSeconds == other.modifiedSeconds
            && modifiedNanoseconds == other.modifiedNanoseconds
    }

    /// Nil if there is no file.
    static func of(_ url: URL) -> FileStatus? {
        var info = stat()
        guard stat(url.path(percentEncoded: false), &info) == 0 else { return nil }
        return FileStatus(
            device: Int64(info.st_dev),
            inode: UInt64(info.st_ino),
            size: Int64(info.st_size),
            modifiedSeconds: info.st_mtimespec.tv_sec,
            modifiedNanoseconds: info.st_mtimespec.tv_nsec,
            // SF_DATALESS: the contents have been evicted from this Mac.
            isDownloaded: info.st_flags & 0x4000_0000 == 0
        )
    }
}

/// The parts of the file system that tests need to imitate: iCloud eviction
/// cannot be produced on demand.
struct FileSystem: Sendable {
    var status: @Sendable (URL) -> FileStatus?
    /// Downloads a file if necessary and reads it. May take a long time.
    var download: @Sendable (URL) async throws -> Data

    static let live = FileSystem(
        status: { FileStatus.of($0) },
        download: { url in
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            // Not on the cooperative pool: this thread blocks until the file
            // arrives.
            return try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result { try NoteFile.read(url) })
                }
            }
        }
    )
}
