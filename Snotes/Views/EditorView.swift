import SnotesCore
import SwiftUI

/// Hosts the AppKit editor of one note.
struct EditorView: NSViewRepresentable {
    let editors: EditorPool
    let document: NoteDocument
    /// Passed in so that a reload from disk updates the view.
    let revision: Int
    /// Refuses edits, for a note whose fonts would be lost.
    let isLocked: Bool
    /// Likewise for a change of settings.
    let style: EditorStyle

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ container: NSView, context: Context) {
        editors.show(document, in: container, style: style, isLocked: isLocked)
    }
}
