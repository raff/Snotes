import AppKit
import SnotesCore

extension Notification.Name {
    /// Asks for a filter to be picked; `object` is true to put its output in a
    /// new note.
    static let runFilter = Notification.Name("runFilter")
}

/// The user's filters, kept on this Mac: they are commands, which must not
/// arrive by sync. A copy goes with the notes only when settings are exported,
/// and is taken from there only when the user imports it.
enum FilterSettings {
    private static let key = "filters"

    static var filters: [Filter] {
        get {
            UserDefaults.standard.data(forKey: key)
                .flatMap { try? JSONDecoder().decode([Filter].self, from: $0) } ?? Filter.defaults
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }

    /// The filter run last, and its command as it was run, which may have been
    /// changed.
    static var last: (id: String, command: String)? {
        get {
            let saved = UserDefaults.standard.stringArray(forKey: "lastFilter")
            return saved?.count == 2 ? (saved![0], saved![1]) : nil
        }
        set { UserDefaults.standard.set(newValue.map { [$0.id, $0.command] }, forKey: "lastFilter") }
    }

    /// Asked once, as an interactive shell can take seconds to start.
    static let shellPath = Task { await FilterRunner.shellPath() }
}

/// One use of Filter: what it applies to, as it was when the command was chosen.
@MainActor
struct FilterJob: Identifiable {
    let id = UUID()
    let intoNewNote: Bool
    private let note: Note
    private weak var textView: NSTextView?
    private let range: NSRange
    private let input: String

    /// The selection of the open note, or else all of it.
    init?(store: NoteStore, editors: EditorPool, intoNewNote: Bool) {
        guard let document = store.selectedDocument, document.content == .text,
              let textView = editors.textView(for: document),
              let note = store.notes.first(where: { $0.id == store.selection })
        else { return nil }
        // Replacing would lose a rich note's formatting.
        guard intoNewNote || (!textView.isRichText && textView.isEditable) else { return nil }
        var range = textView.selectedRange()
        if range.length == 0 { range = NSRange(location: 0, length: (textView.string as NSString).length) }
        self.intoNewNote = intoNewNote
        self.note = note
        self.textView = textView
        self.range = range
        if textView.isRichText, let storage = textView.textStorage {
            input = NoteConversion.plainText(of: storage.attributedSubstring(from: range))
        } else {
            input = (textView.string as NSString).substring(with: range)
        }
    }

    func run(_ command: String, store: NoteStore) async {
        do {
            let output = try await FilterRunner.run(command, on: input, path: FilterSettings.shellPath.value)
            if intoNewNote {
                // A rich note's output is plain text, with no formatting to keep.
                let source = note.format == .richText ? "\(note.title).txt" : note.id
                let ext = (source as NSString).pathExtension
                let stem = (source as NSString).deletingPathExtension
                store.newNote(
                    titled: ext.isEmpty ? "\(stem) filtered" : "\(stem) filtered.\(ext)",
                    like: source,
                    contents: Data(output.utf8)
                )
            } else {
                replace(with: output, store: store)
            }
        } catch {
            store.errorMessage = "“\(command)” failed. \(error.localizedDescription)"
        }
    }

    private func replace(with output: String, store: NoteStore) {
        // Only while the text that was filtered is still there.
        guard let textView, textView.window != nil, textView.isEditable,
              NSMaxRange(range) <= (textView.string as NSString).length,
              (textView.string as NSString).substring(with: range) == input
        else {
            store.errorMessage = "The note changed while the filter ran, so nothing was replaced."
            return
        }
        // A step of its own to undo, apart from any typing.
        textView.breakUndoCoalescing()
        textView.insertText(output, replacementRange: range)
        textView.breakUndoCoalescing()
    }
}
