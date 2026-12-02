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

    /// RTF for dropped or pasted styled text, or nil if it has no styling worth
    /// keeping (a web page's default font is not). Black text is left without a
    /// color, so that it follows the theme.
    static func styledRichData(from text: NSAttributedString) -> Data? {
        guard isStyled(text) else { return nil }
        let copy = NSMutableAttributedString(attributedString: text)
        let whole = NSRange(location: 0, length: copy.length)
        copy.enumerateAttribute(.foregroundColor, in: whole) { value, range, _ in
            if let color = (value as? NSColor)?.usingColorSpace(.deviceRGB),
               color.redComponent + color.greenComponent + color.blueComponent < 0.3 {
                copy.removeAttribute(.foregroundColor, range: range)
            }
        }
        return try? copy.data(from: whole, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    /// Whether the text has anything but a font: bold or italic, a link, an
    /// underline, a color, a list, an alignment, or an image.
    static func isStyled(_ text: NSAttributedString) -> Bool {
        var styled = false
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, _, stop in
            for (key, value) in attributes {
                switch key {
                case .link, .backgroundColor, .attachment:
                    styled = true
                case .underlineStyle, .strikethroughStyle:
                    styled = styled || (value as? Int ?? 0) != 0
                case .font:
                    if let font = value as? NSFont {
                        let traits = NSFontManager.shared.traits(of: font)
                        styled = styled || traits.contains(.boldFontMask) || traits.contains(.italicFontMask)
                    }
                case .foregroundColor:
                    if let color = (value as? NSColor)?.usingColorSpace(.deviceRGB) {
                        styled = styled || color.redComponent + color.greenComponent + color.blueComponent >= 0.3
                    }
                case .paragraphStyle:
                    if let style = value as? NSParagraphStyle {
                        styled = styled || !style.textLists.isEmpty
                            || ![.natural, .left].contains(style.alignment)
                    }
                default:
                    break
                }
            }
            if styled { stop.pointee = true }
        }
        return styled
    }
}
