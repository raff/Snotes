import AppKit
import SwiftUI

/// The search field above the note list.
struct SearchField: NSViewRepresentable {
    @Binding var query: String
    /// Set to true to put the cursor in the field.
    @Binding var wantsFocus: Bool
    /// Up and Down: move through the results.
    let move: (Int) -> Void
    /// Return: go to the current result.
    let submit: () -> Void
    /// Escape: the search is over.
    let cancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "Search All Notes"
        field.setAccessibilityLabel("Search all notes")
        field.delegate = context.coordinator
        // The action covers the clear button, which sends no text change.
        field.target = context.coordinator
        field.action = #selector(Coordinator.changed(_:))
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != query {
            field.stringValue = query
        }
        if wantsFocus {
            DispatchQueue.main.async {
                wantsFocus = false
                field.selectText(nil)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: SearchField

        init(_ parent: SearchField) {
            self.parent = parent
        }

        @objc func changed(_ field: NSSearchField) {
            parent.query = field.stringValue
        }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField {
                changed(field)
            }
        }

        func control(
            _ control: NSControl,
            textView: NSTextView,
            doCommandBy selector: Selector
        ) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)): parent.move(-1)
            case #selector(NSResponder.moveDown(_:)): parent.move(1)
            case #selector(NSResponder.insertNewline(_:)): parent.submit()
            case #selector(NSResponder.cancelOperation(_:)):
                parent.query = ""
                control.abortEditing()
                (control as? NSSearchField)?.stringValue = ""
                parent.cancel()
            default: return false
            }
            return true
        }
    }
}
