import Foundation

/// Where the cursor is, counting lines and columns from 1.
public struct TextPosition: Equatable, Sendable {
    public let line: Int
    /// In characters from the start of the line; a tab is one character.
    public let column: Int

    /// - Parameter offset: in UTF-16 units, as text views report it. Values
    ///   outside the text are moved to its nearest end.
    public init(at offset: Int, in text: NSString) {
        let end = min(max(offset, 0), text.length)
        var line = 1, lineStart = 0, location = 0
        var previous: unichar = 0
        var buffer = [unichar](repeating: 0, count: 4096)
        // Read in blocks: this runs on every cursor move, even in large notes.
        while location < end {
            let count = min(buffer.count, end - location)
            text.getCharacters(&buffer, range: NSRange(location: location, length: count))
            for index in 0..<count {
                let unit = buffer[index]
                switch unit {
                case 0x0A:
                    // The line after CR LF was counted at the CR.
                    if previous != 0x0D { line += 1 }
                    lineStart = location + index + 1
                case 0x0D, 0x2028, 0x2029:
                    line += 1
                    lineStart = location + index + 1
                default:
                    break
                }
                previous = unit
            }
            location += count
        }
        self.line = line
        column = text.substring(with: NSRange(location: lineStart, length: end - lineStart))
            .count + 1
    }
}

/// The size of a text.
public struct TextCounts: Equatable, Sendable {
    /// Characters as a reader sees them, including spaces and line breaks.
    public let characters: Int
    public let words: Int

    /// Takes time in proportion to the text, so large notes are best counted
    /// away from the main thread.
    public init(of text: String) {
        characters = text.count
        var words = 0
        text.enumerateSubstrings(
            in: text.startIndex..<text.endIndex,
            options: [.byWords, .substringNotRequired]
        ) { _, _, _, _ in words += 1 }
        self.words = words
    }
}
