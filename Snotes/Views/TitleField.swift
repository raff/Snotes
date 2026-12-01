import AppKit
import SnotesCore
import SwiftUI

/// The note's title in the toolbar, editable in place. Return or leaving the field renames
/// the note; Escape puts the old title back.
struct TitleField: NSViewRepresentable {
    let noteID: Note.ID
    let title: String
    /// Set to a note's ID to start editing its title.
    @Binding var noteToRename: Note.ID?
    let rename: (Note.ID, String) -> Void
    /// Called when Return or Escape ends editing.
    let done: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: title)
        field.font = .systemFont(ofSize: 17, weight: .semibold)
        // The default colour looks disabled in a toolbar.
        field.textColor = .labelColor
        field.isBordered = false
        field.drawsBackground = false
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingMiddle
        field.cell?.isScrollable = true
        field.placeholderString = "Title"
        field.setAccessibilityLabel("Note title")
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        let coordinator = context.coordinator
        let previous = coordinator.parent
        coordinator.parent = self

        if previous.noteID != noteID, field.currentEditor() != nil {
            // Another note was selected while a title was being edited. A
            // renamed note also changes ID, but only after editing has ended.
            let typed = field.stringValue
            field.abortEditing()
            DispatchQueue.main.async { previous.rename(previous.noteID, typed) }
        }
        if field.currentEditor() == nil {
            field.stringValue = title
        }
        if noteToRename == noteID {
            DispatchQueue.main.async {
                noteToRename = nil
                field.window?.makeFirstResponder(field)
                // As in Finder, leave the extension out of the selection.
                let name = title as NSString
                let stem = name.pathExtension.isEmpty || name.pathExtension.contains(" ")
                    ? name : name.deletingPathExtension as NSString
                field.currentEditor()?.selectedRange = NSRange(location: 0, length: stem.length)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: TitleField
        private var cancelled = false

        init(_ parent: TitleField) {
            self.parent = parent
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            let typed = field.stringValue
            // Show the old title until a successful rename updates the view.
            field.stringValue = parent.title
            if !cancelled { parent.rename(parent.noteID, typed) }
            cancelled = false
        }

        func control(
            _ control: NSControl,
            textView: NSTextView,
            doCommandBy selector: Selector
        ) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                parent.done()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                cancelled = true
                control.abortEditing()
                (control as? NSTextField)?.stringValue = parent.title
                cancelled = false
                parent.done()
                return true
            default:
                return false
            }
        }
    }
}
