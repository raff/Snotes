import AppKit
import SnotesCore

/// Keeps the editors of open notes, and remembers cursor and scroll positions
/// between launches.
@MainActor
final class EditorPool {
    private static let defaultsKey = "editorPositions"

    private var editors: [ObjectIdentifier: NoteEditor] = [:]
    private var statuses: [ObjectIdentifier: (document: NoteDocument, status: EditorStatus)] = [:]
    private var documentToFocus: NoteDocument?
    private var pendingReveal: (document: NoteDocument, matcher: TextMatcher, forFind: Bool, last: Bool)?
    /// One-shot: the next reveal selects the last match, not the first.
    var revealsLastMatch = false
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Gives the cursor to this note's editor when it is next shown.
    func focusWhenShown(_ document: NoteDocument) {
        documentToFocus = document
    }

    /// Highlights `query` in this note's editor, once it is on screen.
    func reveal(_ matcher: TextMatcher, in document: NoteDocument, forFind: Bool) {
        pendingReveal = (document, matcher, forFind, revealsLastMatch)
        revealsLastMatch = false
        DispatchQueue.main.async { self.performPendingReveal() }
    }

    func cancelReveal() {
        pendingReveal = nil
    }

    private func performPendingReveal() {
        guard let pendingReveal,
              let editor = editors[ObjectIdentifier(pendingReveal.document)],
              editor.scrollView.window != nil,
              !editor.isAwaitingRestore
        else { return }
        self.pendingReveal = nil
        editor.reveal(pendingReveal.matcher, forFind: pendingReveal.forFind, last: pendingReveal.last)
    }

    /// The text view showing this note, if there is one.
    func textView(for document: NoteDocument) -> NSTextView? {
        editors[ObjectIdentifier(document)]?.textView
    }

    /// The scroll view showing this note's text, if there is one.
    func scrollView(for document: NoteDocument) -> NSScrollView? {
        editors[ObjectIdentifier(document)]?.scrollView
    }

    /// Moves to the next (or previous) match of `query` in this note.
    func step(_ matcher: TextMatcher, in document: NoteDocument, forward: Bool) -> Bool {
        editors[ObjectIdentifier(document)]?.step(matcher, forward: forward) ?? false
    }

    /// Gives the cursor to this note's editor now, if it is on screen.
    func focus(_ document: NoteDocument) {
        let view = editors[ObjectIdentifier(document)]?.textView
        let window = view?.window ?? NSApp.keyWindow
        window?.makeFirstResponder(view?.window == nil ? nil : view)
    }

    /// The status of this note's editor, which may not have been created yet.
    func status(for document: NoteDocument) -> EditorStatus {
        let key = ObjectIdentifier(document)
        if let entry = statuses[key] { return entry.status }
        let status = EditorStatus()
        statuses[key] = (document, status)
        return status
    }

    /// Makes the editor for `document` the only content of `container`.
    func show(_ document: NoteDocument, in container: NSView, style: EditorStyle, isLocked: Bool) {
        editors = editors.filter { !$0.value.document.isDiscarded }
        statuses = statuses.filter { !$0.value.document.isDiscarded }
        let key = ObjectIdentifier(document)
        let existing = editors[key]
        let editor = existing
            ?? NoteEditor(document: document, style: style, status: status(for: document))
        editors[key] = editor
        editor.use(style)
        editor.textView.isEditable = !isLocked
        editor.reloadIfNeeded()

        if editor.scrollView.superview !== container {
            rememberPositions()
            container.subviews.forEach { $0.removeFromSuperview() }
            editor.scrollView.frame = container.bounds
            editor.scrollView.autoresizingMask = [.width, .height]
            container.addSubview(editor.scrollView)
        }

        let saved = existing == nil ? savedPosition(for: document) : nil
        let wantsFocus = documentToFocus === document
        if wantsFocus { documentToFocus = nil }
        if saved != nil { editor.isAwaitingRestore = true }
        let wantsReveal = pendingReveal?.document === document
        guard saved != nil || wantsFocus || wantsReveal else { return }
        // The view has no window or size until SwiftUI finishes this update.
        DispatchQueue.main.async {
            if let saved {
                editor.restore(saved)
                editor.isAwaitingRestore = false
            }
            if wantsFocus { editor.textView.window?.makeFirstResponder(editor.textView) }
            self.performPendingReveal()
        }
    }

    /// Records the positions of the editors that are on screen.
    func rememberPositions() {
        var all = defaults.dictionary(forKey: Self.defaultsKey) as? [String: [Double]] ?? [:]
        for editor in editors.values where editor.scrollView.window != nil {
            let position = editor.position
            all[path(of: editor.document)] = [
                Double(position.cursor), Double(position.length), position.scroll,
            ]
        }
        defaults.set(all, forKey: Self.defaultsKey)
    }

    private func savedPosition(for document: NoteDocument) -> NoteEditor.Position? {
        let all = defaults.dictionary(forKey: Self.defaultsKey) as? [String: [Double]]
        guard let values = all?[path(of: document)], values.count == 3 else { return nil }
        return NoteEditor.Position(cursor: Int(values[0]), length: Int(values[1]), scroll: values[2])
    }

    private func path(of document: NoteDocument) -> String {
        document.url.path(percentEncoded: false)
    }
}
