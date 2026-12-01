import AppKit

/// The editor's text view. Adds a highlight behind the line with the cursor.
final class NoteTextView: NSTextView {
    var highlightsCurrentLine = false {
        didSet { if highlightsCurrentLine != oldValue { needsDisplay = true } }
    }

    /// A paragraph style to give the empty last paragraph once text is typed in
    /// it. The text system does not keep list styles in the typing attributes
    /// there.
    var pendingParagraphStyle: (location: Int, style: NSParagraphStyle)?

    override func setSelectedRange(_ range: NSRange, affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRange(range, affinity: affinity, stillSelecting: stillSelecting)
        if let pending = pendingParagraphStyle, pending.location != range.location {
            pendingParagraphStyle = nil
        }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let pending = pendingParagraphStyle
        pendingParagraphStyle = nil
        super.insertText(string, replacementRange: replacementRange)
        guard let pending, let storage = textStorage, pending.location < storage.length else { return }
        let paragraph = (self.string as NSString).paragraphRange(
            for: NSRange(location: pending.location, length: 0)
        )
        storage.addAttribute(.paragraphStyle, value: pending.style, range: paragraph)
    }

    /// ⌘-click follows a link; a plain click places the cursor in it, so that
    /// its text can still be edited.
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), isRichText, let storage = textStorage {
            let index = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
            for candidate in [index, index - 1] where candidate >= 0 && candidate < storage.length {
                if let value = storage.attribute(.link, at: candidate, effectiveRange: nil),
                   let url = Self.url(from: value) {
                    NSWorkspace.shared.open(url)
                    return
                }
            }
        }
        super.mouseDown(with: event)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard highlightsCurrentLine, let window, selectedRange().length == 0 else { return }
        // Asking for the caret's rectangle works with either text layout engine.
        var caret = firstRect(forCharacterRange: selectedRange(), actualRange: nil)
        caret = convert(window.convertFromScreen(caret), from: nil)
        let line = NSRect(x: 0, y: caret.minY, width: bounds.width, height: caret.height)
        NSColor.labelColor.withAlphaComponent(0.06).setFill()
        line.intersection(rect).fill()
    }
}
