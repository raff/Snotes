import AppKit

/// The editor's text view. Adds a highlight behind the line with the cursor.
final class NoteTextView: NSTextView {
    var highlightsCurrentLine = false {
        didSet { if highlightsCurrentLine != oldValue { needsDisplay = true } }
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
