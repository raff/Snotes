import Foundation

/// Turns a title typed by the user into a filename.
enum NoteName {
    /// Leaves room under the 255-byte filename limit for a conflict suffix.
    static let byteLimit = 200

    /// The extension of `filename`: what follows the last dot, provided it has
    /// at least one letter and no spaces. So "Plan v1.5" has none.
    static func fileExtension(of filename: String) -> String? {
        guard let dot = filename.lastIndex(of: "."), dot != filename.startIndex else { return nil }
        let suffix = filename[filename.index(after: dot)...]
        guard suffix.contains(where: \.isLetter), !suffix.contains(where: \.isWhitespace) else {
            return nil
        }
        return String(suffix)
    }

    /// The filename for `title`, or nil if nothing usable remains of it.
    ///
    /// `.txt` (`.rtf` for a rich note, `.md` for a Markdown one) is added to a title without an
    /// extension, unless the file being renamed had none either (so "Makefile"
    /// can stay extensionless).
    static func filename(forTitle title: String, replacing old: String) -> String? {
        var name = String(title.unicodeScalars.map { scalar -> Character in
            if scalar == "/" || scalar == ":" { return "-" }
            if CharacterSet.controlCharacters.contains(scalar), scalar.value < 0xA0 { return " " }
            return Character(scalar)
        })
        // Trimming can expose more leading dots, and the reverse.
        while true {
            let trimmed = String(
                name.trimmingCharacters(in: .whitespacesAndNewlines).drop(while: { $0 == "." })
            )
            if trimmed == name { break }
            name = trimmed
        }
        guard !name.isEmpty else { return nil }

        var suffix = ""
        if let found = fileExtension(of: name), found.utf8.count < 20 {
            suffix = ".\(found)"
            name.removeLast(suffix.count)
        } else if let oldExtension = fileExtension(of: old) {
            // A rich or Markdown note keeps its format.
            let old = oldExtension.lowercased()
            suffix = old == "rtf" || old == "md" ? ".\(old)" : ".txt"
        }
        while name.utf8.count + suffix.utf8.count > byteLimit {
            name.removeLast()
        }
        return name + suffix
    }

    /// `filename`, or a numbered variant of it, that clashes with none of
    /// `others` as a filename or as a title. Case is ignored.
    static func unused(_ filename: String, among others: [String]) -> String {
        let key = { (name: String) in name.lowercased() }
        let filenames = Set(others.map(key))
        let titles = Set(others.map { key(Note.title(forFilename: $0)) })
        let suffix = fileExtension(of: filename).map { ".\($0)" } ?? ""
        let stem = String(filename.dropLast(suffix.count))
        var candidate = filename
        var number = 2
        while filenames.contains(key(candidate))
                || titles.contains(key(Note.title(forFilename: candidate))) {
            candidate = "\(stem) \(number)\(suffix)"
            number += 1
        }
        return candidate
    }
}
