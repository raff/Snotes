import Foundation
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Reading rich text files. Writing is done by the editor, which owns the
/// attributed text.
enum RichText {
    /// The text of an RTF file without its formatting, or nil if it cannot be
    /// read. An empty file is an empty note.
    static func plainText(from data: Data) -> String? {
        guard !data.isEmpty else { return "" }
        let text = try? NSAttributedString(
            data: data,
            options: [.documentType: NSAttributedString.DocumentType.rtf],
            documentAttributes: nil
        )
        return text?.string
    }

    /// The names in the file's font table, in order.
    ///
    /// Opening a file replaces a font that is not installed by a similar one,
    /// and saving would then write that one back.
    static func fontNames(in data: Data) -> [String] {
        let text = String(decoding: data.prefix(100_000), as: UTF8.self)
        guard let start = text.range(of: #"{\fonttbl"#) else { return [] }
        // The table ends where its braces balance.
        var depth = 0
        var table = ""
        for character in text[start.lowerBound...] {
            if character == "{" { depth += 1 }
            if character == "}" { depth -= 1 }
            table.append(character)
            if depth == 0 { break }
        }
        // Alternative names and other extras are groups of their own.
        var flat = table.dropFirst().dropLast()
        while let group = flat.range(of: #"\{[^{}]*\}"#, options: .regularExpression) {
            let inner = flat[group]
            // An entry is a group too: keep its words, drop only starred groups.
            flat.replaceSubrange(group, with: inner.hasPrefix(#"{\*"#) ? "" : inner.dropFirst().dropLast() + ";")
        }
        let words = flat
            .replacingOccurrences(of: #"\\[A-Za-z]+-?\d* ?"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\\'[0-9a-fA-F]{2}"#, with: "", options: .regularExpression)
        return words.split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != "fonttbl" }
    }

    /// Names in the font table that no installed font answers to, by full or
    /// family name.
    @MainActor
    static func missingFonts(in data: Data) -> [String] {
        var seen = Set<String>()
        return fontNames(in: data).filter { name in
            seen.insert(name).inserted && !isInstalled(name)
        }
    }

    @MainActor
    private static func isInstalled(_ name: String) -> Bool {
        #if canImport(AppKit)
        NSFont(name: name, size: 12) != nil
            || NSFontManager.shared.availableFontFamilies.contains(name)
        #elseif canImport(UIKit)
        UIFont(name: name, size: 12) != nil || UIFont.familyNames.contains(name)
        #else
        true
        #endif
    }
}
