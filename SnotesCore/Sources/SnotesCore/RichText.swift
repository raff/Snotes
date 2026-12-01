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
}
