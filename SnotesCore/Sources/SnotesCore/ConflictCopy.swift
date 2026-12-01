import Foundation

/// A second version of a note, kept beside it under a new name.
enum ConflictCopy {
    /// Writes `data` as "Name (conflict YYYY-MM-DD HHmm).ext" next to `url`,
    /// never replacing a file. Returns the new file.
    static func write(_ data: Data, of url: URL, date: Date) throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HHmm"
        let name = url.lastPathComponent as NSString
        let base = "\(name.deletingPathExtension) (conflict \(formatter.string(from: date)))"
        let suffix = name.pathExtension.isEmpty ? "" : ".\(name.pathExtension)"
        var number = 1
        while true {
            let candidate = url.deletingLastPathComponent()
                .appending(path: (number == 1 ? base : "\(base) \(number)") + suffix)
            do {
                try NoteFile.create(candidate, containing: data)
                return candidate
            } catch CocoaError.fileWriteFileExists where number < 100 {
                number += 1
            }
        }
    }
}
