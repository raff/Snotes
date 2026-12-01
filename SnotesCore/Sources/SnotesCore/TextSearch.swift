import Foundation

/// The part of a line around a match.
public struct Excerpt: Equatable, Sendable {
    public let before: String
    public let match: String
    public let after: String
}

public enum TextSearch {
    /// The first match of `query`, ignoring case and diacritics.
    public static func firstMatch(of query: String, in text: String) -> Range<String.Index>? {
        text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive])
    }

    /// The last match of `query`, ignoring case and diacritics.
    public static func lastMatch(of query: String, in text: String) -> Range<String.Index>? {
        text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive, .backwards])
    }

    /// One line of context around `match`, short enough for a list row.
    static func excerpt(of text: String, around match: Range<String.Index>) -> Excerpt {
        let leading = 24, trailing = 80
        let line = text.lineRange(for: match.lowerBound..<match.lowerBound)
        let lineEnd = text[line].lastIndex(where: { !$0.isNewline })
            .map { text.index(after: $0) } ?? match.lowerBound
        let matchEnd = max(match.lowerBound, min(match.upperBound, lineEnd))
        let flatten = { (part: Substring) in
            String(part.map { $0.isWhitespace ? " " : $0 })
        }

        var before = text[line.lowerBound..<match.lowerBound].drop(while: \.isWhitespace)
        var prefix = ""
        if before.count > leading {
            before = before.suffix(leading)
            prefix = "…"
        }
        return Excerpt(
            before: prefix + flatten(before),
            match: flatten(text[match.lowerBound..<matchEnd].prefix(trailing)),
            after: flatten(text[matchEnd..<max(matchEnd, lineEnd)].prefix(trailing))
        )
    }
}
