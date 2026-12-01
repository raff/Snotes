import AppKit
import SnotesCore

/// The text view for one open note. Each note has its own, so undo history,
/// cursor and scroll position are never shared between notes.
@MainActor
final class NoteEditor: NSObject, NSTextViewDelegate {
    struct Position {
        var cursor: Int
        var length: Int
        var scroll: Double
    }

    let document: NoteDocument
    let scrollView: NSScrollView
    let textView: NSTextView
    private let undo = UndoManager()
    private var loadedRevision: Int?

    init(document: NoteDocument) {
        self.document = document
        scrollView = NSTextView.scrollableTextView()
        textView = scrollView.documentView as! NSTextView
        super.init()
        configure()
        reloadIfNeeded()
    }

    /// Shows the document's text again if it was replaced from disk.
    func reloadIfNeeded() {
        guard loadedRevision != document.revision else { return }
        let selected = textView.selectedRange()
        let isReload = loadedRevision != nil
        loadedRevision = document.revision
        textView.string = document.text
        // Earlier undo steps refer to text that is gone.
        undo.removeAllActions()
        select(isReload ? selected : NSRange(location: 0, length: 0))
    }

    var position: Position {
        let selected = textView.selectedRange()
        return Position(
            cursor: selected.location,
            length: selected.length,
            scroll: scrollView.contentView.bounds.origin.y
        )
    }

    /// Call once the view is in a window, so that it has been laid out.
    func restore(_ position: Position) {
        select(NSRange(location: position.cursor, length: position.length))
        textView.scrollRangeToVisible(textView.selectedRange())
        // The text may be shorter than when the position was recorded.
        let clip = scrollView.contentView
        var bounds = clip.bounds
        bounds.origin.y = position.scroll
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    func textDidChange(_ notification: Notification) {
        document.textDidChange { [textView] in textView.string }
    }

    func undoManager(for view: NSTextView) -> UndoManager? {
        undo
    }

    private func select(_ range: NSRange) {
        let end = (textView.string as NSString).length
        let location = min(max(range.location, 0), end)
        textView.setSelectedRange(NSRange(
            location: location,
            length: min(max(range.length, 0), end - location)
        ))
    }

    private func configure() {
        textView.delegate = self
        textView.allowsUndo = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.textContainerInset = NSSize(width: 4, height: 8)
        // Nothing may change what was typed or pasted: snippets must stay exact.
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.smartInsertDeleteEnabled = false
    }
}
