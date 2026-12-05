import Foundation

extension String {
    /// The edit that checks or unchecks the task ("- [ ] …") on a line, or nil
    /// if that line is not a task.
    /// - Parameter line: counted from 0, as the Markdown renderer counts.
    public func taskToggle(onLine line: Int) -> (range: NSRange, replacement: String)? {
        let text = self as NSString
        var start = 0
        var number = 0
        while start < text.length {
            // Not `lineRange`, which also breaks at U+2028 and such; Markdown
            // does not.
            var end = start
            while end < text.length, text.character(at: end) != 10, text.character(at: end) != 13 { end += 1 }
            var next = end + 1
            if next < text.length, text.character(at: end) == 13, text.character(at: next) == 10 { next += 1 }
            if number == line {
                // Quote and list markers, then the box.
                let pattern = #"^(?:[ \t]*(?:>|[-*+][ \t]|\d+[.)][ \t]))+[ \t]*\[([ xX])\][ \t]"#
                guard let expression = try? NSRegularExpression(pattern: pattern),
                      let match = expression.firstMatch(
                          in: self, range: NSRange(location: start, length: end - start)
                      )
                else { return nil }
                let box = match.range(at: 1)
                return (box, text.substring(with: box) == " " ? "x" : " ")
            }
            start = next
            number += 1
        }
        return nil
    }
}
