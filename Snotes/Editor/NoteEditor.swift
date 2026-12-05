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
    let textView: NoteTextView
    private let undo = UndoManager()
    private var loadedRevision: Int?
    private var style: EditorStyle
    private let status: EditorStatus
    private var isPositionUpdatePending = false
    private var areCountsStale = false
    private var countTask: Task<Void, Never>?
    /// True from creation with a saved position until it has been restored.
    var isAwaitingRestore = false

    init(document: NoteDocument, style: EditorStyle, status: EditorStatus) {
        self.document = document
        self.style = style
        self.status = status
        scrollView = NoteTextView.scrollableTextView()
        textView = scrollView.documentView as! NoteTextView
        super.init()
        configure()
        textView.highlightsCurrentLine = style.highlightsCurrentLine
        showLineNumbers(style.showsLineNumbers && !isRich)
        wrapLines(style.wrapsLines || isRich)
        // Bold with nothing selected changes only what is typed next.
        NotificationCenter.default.addObserver(
            forName: NSTextView.didChangeTypingAttributesNotification,
            object: textView,
            queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.updatePosition() } }
        // The text view does not report every Undo and Redo, such as that of a
        // task checked in the preview, and the change would not be saved.
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(forName: name, object: undo, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.textChanged() }
            }
        }
        reloadIfNeeded()
    }

    /// Shows the document's text again if it was replaced from disk.
    func reloadIfNeeded() {
        guard loadedRevision != document.revision else { return }
        let selected = textView.selectedRange()
        let isReload = loadedRevision != nil
        loadedRevision = document.revision
        if isRich {
            showRichText()
        } else {
            textView.string = document.text
        }
        applyStyle()
        updateCounts()
        // Earlier undo steps refer to text that is gone.
        undo.removeAllActions()
        select(isReload ? selected : NSRange(location: 0, length: 0))
        updatePosition()
    }

    /// What text without formatting of its own looks like in a rich note.
    private var richDefaults: [NSAttributedString.Key: Any] {
        [.font: style.richFont, .foregroundColor: NSColor.textColor]
    }

    private var isRich: Bool { document.isRich }

    private func showRichText() {
        let loaded = document.richData.flatMap { data -> NSAttributedString? in
            guard !data.isEmpty else { return nil }
            return try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            )
        }
        let text = NSMutableAttributedString(
            attributedString: loaded ?? NSAttributedString(string: "", attributes: richDefaults)
        )
        // Text with no color of its own follows the theme, as in the plain editor.
        let whole = NSRange(location: 0, length: text.length)
        text.enumerateAttribute(.foregroundColor, in: whole) { value, range, _ in
            if value == nil { text.addAttribute(.foregroundColor, value: NSColor.textColor, range: range) }
        }
        textView.textStorage?.setAttributedString(text)
        textView.typingAttributes = richDefaults
    }

    /// The RTF to save. The theme's own text color is left out, since it would
    /// be written as black or white, whichever the theme is now.
    private static func richData(of textView: NSTextView) -> Data {
        guard let storage = textView.textStorage else { return Data() }
        let copy = NSMutableAttributedString(attributedString: storage)
        let whole = NSRange(location: 0, length: copy.length)
        copy.enumerateAttribute(.foregroundColor, in: whole) { value, range, _ in
            if let color = value as? NSColor, color == NSColor.textColor {
                copy.removeAttribute(.foregroundColor, range: range)
            }
        }
        return (try? copy.data(from: whole, documentAttributes: [
            .documentType: NSAttributedString.DocumentType.rtf,
        ])) ?? Data()
    }

    func use(_ style: EditorStyle) {
        guard self.style != style else { return }
        self.style = style
        textView.highlightsCurrentLine = style.highlightsCurrentLine
        showLineNumbers(style.showsLineNumbers && !isRich)
        applyStyle()
        wrapLines(style.wrapsLines || isRich)
    }

    /// Wraps long lines at the window's edge, or lets them run on, to be
    /// scrolled sideways.
    private func wrapLines(_ wraps: Bool) {
        // A new text view wraps, so there is nothing to do until that changes.
        guard let container = textView.textContainer, container.widthTracksTextView != wraps else { return }
        let endless = CGFloat.greatestFiniteMagnitude
        scrollView.hasHorizontalScroller = !wraps
        textView.isHorizontallyResizable = !wraps
        textView.maxSize = NSSize(width: endless, height: endless)
        container.widthTracksTextView = wraps
        // Not through `layoutManager`, which would change the text engine.
        if wraps {
            // The line numbers lie over the left of the content area.
            let insets = scrollView.contentView.contentInsets
            let width = scrollView.contentSize.width - insets.left - insets.right
            textView.frame.size.width = width
            container.size = NSSize(width: width, height: endless)
        } else {
            container.size = NSSize(width: endless, height: endless)
        }
        textView.needsDisplay = true
        textView.scrollRangeToVisible(textView.selectedRange())
        // Nothing is left to the side, but a view scrolled there stays there.
        if wraps { scrollToLeftEdge() }
    }

    /// The leftmost place allowed allows for the line numbers.
    private func scrollToLeftEdge() {
        let clip = scrollView.contentView
        var bounds = clip.bounds
        bounds.origin.x = -scrollView.frame.width
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scrollView.reflectScrolledClipView(clip)
    }

    private func showLineNumbers(_ show: Bool) {
        let clip = scrollView.contentView
        let wasAtLeftEdge = clip.bounds.minX <= -clip.contentInsets.left + 1
        if show, scrollView.verticalRulerView as? LineNumberRuler == nil {
            scrollView.verticalRulerView = LineNumberRuler(textView: textView, scrollView: scrollView)
            scrollView.hasVerticalRuler = true
        }
        scrollView.rulersVisible = show
        (scrollView.verticalRulerView as? LineNumberRuler)?.font = .monospacedDigitSystemFont(
            ofSize: max(9, style.fontSize * 0.85), weight: .regular
        )
        // The line numbers coming or going moves the left edge.
        scrollView.tile()
        if wasAtLeftEdge { scrollToLeftEdge() }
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

    /// Selects and highlights the first match of `query`, if there is one.
    ///
    /// - Parameter forFind: also make it the text that ⌘G and ⌘F look for.
    /// - Parameter last: select the last match instead.
    func reveal(_ matcher: TextMatcher, forFind: Bool, last: Bool = false) {
        let text = textView.string as NSString
        let whole = NSRange(location: 0, length: text.length)
        guard let range = last
            ? matcher.lastMatch(in: text, range: whole)
            : matcher.firstMatch(in: text, range: whole)
        else { return }
        show(range, forFind: forFind)
    }

    /// Selects the match after (or before) the selection. False if there is
    /// none.
    func step(_ matcher: TextMatcher, forward: Bool) -> Bool {
        let text = textView.string as NSString
        let selected = textView.selectedRange()
        let found = forward
            ? matcher.firstMatch(
                in: text,
                range: NSRange(location: NSMaxRange(selected), length: text.length - NSMaxRange(selected))
            )
            : matcher.lastMatch(in: text, range: NSRange(location: 0, length: selected.location))
        guard let found else { return false }
        show(found, forFind: true)
        return true
    }

    private func show(_ range: NSRange, forFind: Bool) {
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
        textView.showFindIndicator(for: range)
        guard forFind else { return }
        // This is "Use Selection for Find". Writing the find pasteboard
        // directly is not noticed until later.
        let action = NSMenuItem()
        action.tag = NSTextFinder.Action.setSearchString.rawValue
        textView.performTextFinderAction(action)
    }

    func textDidChange(_ notification: Notification) {
        textChanged()
    }

    private func textChanged() {
        document.textDidChange(
            { [textView] in textView.string },
            // Holds the text view, not the editor, so that a save never finds
            // nothing to write.
            rich: isRich ? { [textView] in Self.richData(of: textView) } : nil
        )
        status.edits += 1
        updateCounts()
        updatePosition()
    }

    /// A plain click only places the cursor, so that a link's text can be
    /// edited. ⌘-click opens it, in `NoteTextView.mouseDown`.
    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        true
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard isRich, textView.isInList else { return false }
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): return textView.continueList()
        // In a list, Tab and Shift-Tab change the level.
        case #selector(NSResponder.insertTab(_:)): textView.changeIndent(by: 1); return true
        case #selector(NSResponder.insertBacktab(_:)): textView.changeIndent(by: -1); return true
        default: return false
        }
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        if style.highlightsCurrentLine { textView.needsDisplay = true }
        updatePosition()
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

    /// Attributes are set directly, which neither counts as an edit nor can be
    /// undone.
    private func applyStyle() {
        guard !isRich else {
            // A note's own fonts are part of it; the settings only reach text
            // that has none.
            if textView.textStorage?.length == 0 { textView.typingAttributes = richDefaults }
            return
        }
        let attributes = style.textAttributes
        textView.defaultParagraphStyle = attributes[.paragraphStyle] as? NSParagraphStyle
        textView.typingAttributes = attributes
        if let storage = textView.textStorage {
            storage.setAttributes(attributes, range: NSRange(location: 0, length: storage.length))
        }
    }

    /// Updates the status later, as this can be called during a view update.
    private func updatePosition() {
        guard !isPositionUpdatePending else { return }
        isPositionUpdatePending = true
        DispatchQueue.main.async { [self] in
            isPositionUpdatePending = false
            guard let storage = textView.textStorage else { return }
            if isRich {
                let format = textView.formatState
                if format != status.format { status.format = format }
            }
            let hasSelection = textView.selectedRange().length > 0
            if hasSelection != status.hasSelection { status.hasSelection = hasSelection }
            status.position = TextPosition(
                at: textView.selectedRange().location,
                in: storage.mutableString
            )
        }
    }

    /// Counts in the background, at intervals while typing continues.
    private func updateCounts() {
        areCountsStale = true
        guard countTask == nil else { return }
        countTask = Task { [weak self] in
            while let self, areCountsStale {
                if status.counts != nil {
                    try? await Task.sleep(for: .milliseconds(250))
                }
                areCountsStale = false
                let text = textView.string
                status.counts = await Task.detached { TextCounts(of: text) }.value
            }
            self?.countTask = nil
        }
    }

    private func configure() {
        textView.delegate = self
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isRichText = isRich
        // Off by default in this kind of text view; without it the font manager
        // does not know the selected font, so Bold, Italic and the font panel
        // do nothing.
        textView.usesFontPanel = isRich
        textView.importsGraphics = false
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
