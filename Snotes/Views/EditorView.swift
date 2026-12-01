import SnotesCore
import SwiftUI

/// Hosts the AppKit editor of one note.
struct EditorView: NSViewRepresentable {
    let editors: EditorPool
    let document: NoteDocument
    /// Passed in so that a reload from disk updates the view.
    let revision: Int
    /// Likewise for a change of settings.
    let style: EditorStyle

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ container: NSView, context: Context) {
        editors.show(document, in: container, style: style)
    }
}
