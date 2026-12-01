import AppKit
import SnotesCore

/// Keeps the editors of open notes, and remembers cursor and scroll positions
/// between launches.
@MainActor
final class EditorPool {
    private static let defaultsKey = "editorPositions"

    private var editors: [ObjectIdentifier: NoteEditor] = [:]
    private var documentToFocus: NoteDocument?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Gives the cursor to this note's editor when it is next shown.
    func focusWhenShown(_ document: NoteDocument) {
        documentToFocus = document
    }

    /// Gives the cursor to this note's editor now, if it is on screen.
    func focus(_ document: NoteDocument) {
        let view = editors[ObjectIdentifier(document)]?.textView
        let window = view?.window ?? NSApp.keyWindow
        window?.makeFirstResponder(view?.window == nil ? nil : view)
    }

    /// Makes the editor for `document` the only content of `container`.
    func show(_ document: NoteDocument, in container: NSView) {
        editors = editors.filter { !$0.value.document.isDiscarded }
        let key = ObjectIdentifier(document)
        let existing = editors[key]
        let editor = existing ?? NoteEditor(document: document)
        editors[key] = editor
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
        guard saved != nil || wantsFocus else { return }
        // The view has no window or size until SwiftUI finishes this update.
        DispatchQueue.main.async {
            if let saved { editor.restore(saved) }
            if wantsFocus { editor.textView.window?.makeFirstResponder(editor.textView) }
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
