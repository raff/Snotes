import AppKit

/// The contents of a note when it changes between plain and rich.
enum NoteConversion {
    /// RTF for a plain note's text. With no color of its own, the text follows
    /// the theme, as in any rich note.
    static func richData(from text: String, font: NSFont) -> Data {
        let rich = NSAttributedString(string: text, attributes: [.font: font])
        return (try? rich.data(
            from: NSRange(location: 0, length: rich.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )) ?? Data()
    }

    /// The text of a rich note, with its lists written out as typed markers
    /// ("•", "1.") since formatting cannot be kept.
    static func plainText(of text: NSAttributedString) -> String {
        let string = text.string as NSString
        var result = ""
        var previousList: NSTextList?
        var number = 0
        var location = 0
        while location < string.length {
            let paragraph = string.paragraphRange(for: NSRange(location: location, length: 0))
            let style = text.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil)
                as? NSParagraphStyle
            if let lists = style?.textLists, let list = lists.last {
                number = list === previousList ? number + 1 : 1
                previousList = list
                var marker = list.marker(forItemNumber: number)
                if marker.first?.isLetter == true || marker.first?.isNumber == true { marker += "." }
                result += String(repeating: "    ", count: lists.count - 1) + marker + "\t"
            } else {
                previousList = nil
            }
            result += string.substring(with: paragraph)
            location = NSMaxRange(paragraph)
        }
        return result
    }
}
