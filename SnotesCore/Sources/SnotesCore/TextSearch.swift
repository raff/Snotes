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

/// Finds a search query in text: as plain words, or as a regular expression.
///
/// Plain words ignore case and diacritics. A pattern ignores case only, and
/// `^` and `$` match at the ends of lines.
public final class TextMatcher: @unchecked Sendable {
    private let query: String
    private let regex: NSRegularExpression?

    /// Throws if `isRegex` and the query is not a valid pattern.
    public init(query: String, isRegex: Bool) throws {
        self.query = query
        // ponytail: no time limit, so a pattern that backtracks badly can
        // stall a search; add one if that ever happens.
        regex = isRegex
            ? try NSRegularExpression(pattern: query, options: [.caseInsensitive, .anchorsMatchLines])
            : nil
    }

    public func firstMatch(in text: NSString, range: NSRange) -> NSRange? {
        guard let regex else {
            let found = text.range(of: query, options: Self.options, range: range)
            return found.location == NSNotFound ? nil : found
        }
        var result: NSRange?
        regex.enumerateMatches(in: text as String, range: range) { match, _, stop in
            // A pattern like "a*" also matches nothing, which is no result.
            if let found = match?.range, found.length > 0 {
                result = found
                stop.pointee = true
            }
        }
        return result
    }

    public func lastMatch(in text: NSString, range: NSRange) -> NSRange? {
        guard let regex else {
            let found = text.range(of: query, options: Self.options.union(.backwards), range: range)
            return found.location == NSNotFound ? nil : found
        }
        var result: NSRange?
        regex.enumerateMatches(in: text as String, range: range) { match, _, _ in
            if let found = match?.range, found.length > 0 { result = found }
        }
        return result
    }

    public func firstMatch(in text: String) -> Range<String.Index>? {
        let whole = NSRange(location: 0, length: (text as NSString).length)
        return firstMatch(in: text as NSString, range: whole).flatMap { Range($0, in: text) }
    }

    private static let options: NSString.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
}
