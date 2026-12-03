import AppKit
import SnotesCore
import UniformTypeIdentifiers

/// Saving a note as PDF or HTML, and printing it. A Markdown note comes out as
/// its preview shows it (see `MarkdownExport`).
@MainActor
enum NoteExport {
    /// The text of a note as shown now, formatted if the note is rich.
    static func content(of document: NoteDocument, in view: NSTextView?) -> NSAttributedString {
        if document.isRich, let storage = view?.textStorage {
            let copy = NSMutableAttributedString(attributedString: storage)
            // The theme's text color would print white in a dark theme.
            let whole = NSRange(location: 0, length: copy.length)
            copy.enumerateAttribute(.foregroundColor, in: whole) { value, range, _ in
                if let color = value as? NSColor, color == NSColor.textColor {
                    copy.removeAttribute(.foregroundColor, range: range)
                }
            }
            return copy
        }
        let text = view?.string ?? document.text
        return NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor.black,
        ])
    }

    /// A text view as wide as a page's text, for printing or making a PDF.
    private static func printView(for text: NSAttributedString, info: NSPrintInfo) -> NSTextView {
        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        // The older text layout: only it draws tables.
        let view = NSTextView(usingTextLayoutManager: false)
        view.frame = NSRect(x: 0, y: 0, width: width, height: 100)
        view.isVerticallyResizable = true
        view.textContainer?.widthTracksTextView = true
        view.textStorage?.setAttributedString(text)
        // Black on white whatever the theme.
        view.appearance = NSAppearance(named: .aqua)
        view.sizeToFit()
        return view
    }

    private static func printInfo() -> NSPrintInfo {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.topMargin = 54
        info.bottomMargin = 54
        info.leftMargin = 54
        info.rightMargin = 54
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        return info
    }

    static func print(_ text: NSAttributedString, title: String) {
        let info = printInfo()
        let operation = NSPrintOperation(view: printView(for: text, info: info), printInfo: info)
        operation.jobTitle = title
        operation.run()
    }

    static func exportPDF(_ text: NSAttributedString, title: String) {
        guard let url = askWhere(title: title, type: .pdf) else { return }
        let info = printInfo()
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        let operation = NSPrintOperation(view: printView(for: text, info: info), printInfo: info)
        operation.jobTitle = title
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        if !operation.run() { fail("Could not save the PDF.") }
    }

    static func exportHTML(_ text: NSAttributedString, title: String, isRich: Bool) {
        guard let url = askWhere(title: title, type: .html) else { return }
        do {
            try html(for: text, title: title, isRich: isRich).write(to: url, options: .atomic)
        } catch {
            fail("Could not save the file. \(error.localizedDescription)")
        }
    }

    static func html(for text: NSAttributedString, title: String, isRich: Bool) throws -> Data {
        if isRich {
            let whole = NSRange(location: 0, length: text.length)
            return try text.data(from: whole, documentAttributes: [
                .documentType: NSAttributedString.DocumentType.html,
                .characterEncoding: String.Encoding.utf8.rawValue,
                .title: title,
            ])
        }
        let escaped = text.string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        let page = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <title>\(title.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;"))</title>
        </head>
        <body>
        <pre style="white-space: pre-wrap; font-family: ui-monospace, Menlo, monospace;">\(escaped)</pre>
        </body>
        </html>

        """
        return Data(page.utf8)
    }

    // MARK: Markdown

    static func printMarkdown(_ markdown: String, title: String) {
        let info = printInfo()
        renderingMarkdown(markdown, info: info, failure: "Could not print the note.") {
            // False also means that the user cancelled.
            _ = try await $0.print(info: info, title: title, showsPanel: true)
        }
    }

    static func exportMarkdownPDF(_ markdown: String, title: String) {
        guard let url = askWhere(title: title, type: .pdf) else { return }
        let info = printInfo()
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        renderingMarkdown(markdown, info: info, failure: "Could not save the PDF.") {
            if try await !$0.print(info: info, title: title, showsPanel: false) {
                fail("Could not save the PDF.")
            }
        }
    }

    static func exportMarkdownHTML(_ markdown: String, title: String) {
        guard let url = askWhere(title: title, type: .html) else { return }
        renderingMarkdown(markdown, info: printInfo(), failure: "Could not save the file.") {
            try await $0.html(title: title).write(to: url, options: .atomic)
        }
    }

    private static func renderingMarkdown(
        _ markdown: String,
        info: NSPrintInfo,
        failure: String,
        then use: @escaping @MainActor (MarkdownExport) async throws -> Void
    ) {
        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        Task {
            do {
                try await use(MarkdownExport.rendered(markdown, width: width))
            } catch {
                fail("\(failure) \(error.localizedDescription)")
            }
        }
    }

    private static func askWhere(title: String, type: UTType) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = title
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    private static func fail(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Export Failed"
        alert.informativeText = message
        alert.runModal()
    }
}
