import AppKit
import SnotesCore
import SwiftUI

/// What can be done to the note selected in the sidebar.
struct NoteActions {
    let rename: () -> Void
    let moveToTrash: () -> Void
    let isFavorite: Bool
    let toggleFavorite: () -> Void
    /// Nil when the note cannot move that way.
    let moveUp: (() -> Void)?
    let moveDown: (() -> Void)?
}

extension KeyboardShortcut {
    static let toggleFavorite = KeyboardShortcut("d")
    static let moveFavoriteUp = KeyboardShortcut(.upArrow, modifiers: [.command, .control])
    static let moveFavoriteDown = KeyboardShortcut(.downArrow, modifiers: [.command, .control])
}

extension Notification.Name {
    static let searchAllNotes = Notification.Name("searchAllNotes")
}

extension FocusedValues {
    /// Present only while the sidebar has the keyboard, so that ⌘⌫ keeps its
    /// text-editing meaning everywhere else.
    @Entry var noteActions: NoteActions?
}

struct NoteCommands: Commands {
    let store: NoteStore
    let search: NoteSearch
    let editors: EditorPool
    @FocusedValue(\.noteActions) private var actions
    @AppStorage(PreferenceKey.showsStatusBar) private var showsStatusBar = true
    @AppStorage(PreferenceKey.newNotesAreRich) private var newNotesAreRich = false
    @AppStorage(PreferenceKey.showsFormatBar) private var showsFormatBar = true
    @AppStorage(PreferenceKey.showsMarkdownPreview) private var showsMarkdownPreview = true
    @AppStorage(PreferenceKey.richFontFamily) private var richFontFamily = EditorStyle.systemMonospaced
    @AppStorage(PreferenceKey.richFontSize) private var richFontSize = EditorStyle.defaultRichFontSize

    /// Goes to the next match of the search in the open note, or else in the
    /// next note of the results, wrapping around.
    private func step(forward: Bool) {
        guard search.isActive, let matcher = search.matcher,
              let document = store.selectedDocument else { return }
        if editors.step(matcher, in: document, forward: forward) { return }
        let ids = search.results.map(\.id)
        guard !ids.isEmpty else { return }
        let next: Int
        if let current = ids.firstIndex(of: store.selection ?? "") {
            next = (current + (forward ? 1 : ids.count - 1)) % ids.count
        } else {
            next = forward ? 0 : ids.count - 1
        }
        editors.revealsLastMatch = !forward
        if ids[next] == store.selection {
            // No selection change will reveal it.
            editors.reveal(matcher, in: document, forFind: true)
        } else {
            store.selection = ids[next]
        }
    }

    private var canExport: Bool {
        selectedNote != nil && store.selectedDocument?.content == .text
    }

    /// Hands the open note's text and title to an export or print action.
    private func export(_ action: (NSAttributedString, String) -> Void) {
        guard let note = selectedNote, let document = store.selectedDocument else { return }
        action(NoteExport.content(of: document, in: editors.textView(for: document)), note.title)
    }

    private var selectedNote: Note? {
        store.notes.first { $0.id == store.selection }
    }

    /// Turns the selected note into one of another format. The original goes
    /// to the Trash.
    private func convertSelectedNote(to format: NoteFormat) {
        guard let note = selectedNote, let document = store.selectedDocument,
              note.format != format else { return }
        let view = editors.textView(for: document)
        if format == .richText {
            let font = EditorStyle(richFontFamily: richFontFamily, richFontSize: richFontSize).richFont
            let text = view?.string ?? document.text
            store.convert(note.id, to: .richText, contents: NoteConversion.richData(from: text, font: font))
            return
        }
        // Plain and Markdown notes are both plain text, so only a rich note
        // loses anything.
        var text = view?.string ?? document.text
        if note.format == .richText {
            let alert = NSAlert()
            alert.messageText = "Convert “\(note.title)” to a \(format == .markdown ? "Markdown" : "plain") note?"
            alert.informativeText = "Fonts, styles, colors and links will be lost. Lists keep their markers as text. The rich note goes to the Trash."
            alert.addButton(withTitle: "Convert")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            text = view?.textStorage.map(NoteConversion.plainText(of:)) ?? document.text
        }
        store.convert(note.id, to: format, contents: Data(text.utf8))
    }

    private var currentTextView: NSTextView? {
        NSApp.keyWindow?.firstResponder as? NSTextView
    }

    /// Formatting applies to rich notes only.
    private var currentRichTextView: NSTextView? {
        currentTextView.flatMap { $0.isRichText && !$0.isFieldEditor ? $0 : nil }
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Note") {
                // An empty note matches no search, so would not be listed.
                search.query = ""
                store.newNote(focusing: editors)
            }
            .keyboardShortcut("n")
            // The other format from the one New Note makes.
            Button(newNotesAreRich ? "New Plain Note" : "New Rich Note") {
                search.query = ""
                store.newNote(format: newNotesAreRich ? .plainText : .richText, focusing: editors)
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("New Markdown Note") {
                search.query = ""
                store.newNote(format: .markdown, focusing: editors)
            }
            Menu("Convert to") {
                Button("Plain Note") { convertSelectedNote(to: .plainText) }
                    .disabled(selectedNote?.format == .plainText)
                Button("Rich Note") { convertSelectedNote(to: .richText) }
                    .disabled(selectedNote?.format == .richText)
                Button("Markdown Note") { convertSelectedNote(to: .markdown) }
                    .disabled(selectedNote?.format == .markdown)
            }
            .disabled(selectedNote == nil || store.selectedDocument?.content != .text)
            Divider()
            Button("Rename") { actions?.rename() }
                .disabled(actions == nil)
            Button("Move to Trash") { actions?.moveToTrash() }
                .keyboardShortcut(.delete)
                .disabled(actions == nil)
            Divider()
            Button(actions?.isFavorite == true ? "Remove from Favorites" : "Add to Favorites") {
                actions?.toggleFavorite()
            }
            .keyboardShortcut(.toggleFavorite)
            .disabled(actions == nil)
            Button("Move Up") { actions?.moveUp?() }
                .keyboardShortcut(.moveFavoriteUp)
                .disabled(actions?.moveUp == nil)
            Button("Move Down") { actions?.moveDown?() }
                .keyboardShortcut(.moveFavoriteDown)
                .disabled(actions?.moveDown == nil)
        }
        CommandGroup(after: .pasteboard) {
            Button("Paste and Match Style") {
                currentTextView?.pasteAsPlainText(nil)
            }
            .keyboardShortcut("v", modifiers: [.command, .option, .shift])
        }
        CommandMenu("Format") {
            Button("Bold") { currentRichTextView?.toggleTrait(.boldFontMask) }
                .keyboardShortcut("b")
            Button("Italic") { currentRichTextView?.toggleTrait(.italicFontMask) }
                .keyboardShortcut("i")
            Button("Underline") { currentRichTextView?.underline(nil) }
                .keyboardShortcut("u")
            Divider()
            Button("Show Fonts") { NSFontManager.shared.orderFrontFontPanel(nil) }
                .keyboardShortcut("t")
            Button("Show Colors") { NSApp.orderFrontColorPanel(nil) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Divider()
            Button("Align Left") { currentRichTextView?.align(.left) }
                .keyboardShortcut("{")
            Button("Center") { currentRichTextView?.align(.center) }
                .keyboardShortcut("|")
            Button("Align Right") { currentRichTextView?.align(.right) }
                .keyboardShortcut("}")
            Button("Justify") { currentRichTextView?.align(.justified) }
                .keyboardShortcut("j", modifiers: [.command, .option])
            Divider()
            Button("Bulleted List") { currentRichTextView?.toggleList(.disc) }
                .keyboardShortcut("8", modifiers: [.command, .shift])
            Button("Numbered List") { currentRichTextView?.toggleList(.decimal) }
                .keyboardShortcut("7", modifiers: [.command, .shift])
            Button("Increase Indent") { currentRichTextView?.changeIndent(by: 1) }
                .keyboardShortcut("]")
            Button("Decrease Indent") { currentRichTextView?.changeIndent(by: -1) }
                .keyboardShortcut("[")
            Divider()
            Button("Add Link…") { currentRichTextView?.askForLink() }
                .keyboardShortcut("k")
            Button("Remove Link") { currentRichTextView?.removeLink() }
            Button("Open Link") { currentRichTextView?.openLinkAtSelection() }
            Divider()
            Toggle("Show Format Bar", isOn: $showsFormatBar)
        }
        CommandGroup(replacing: .printItem) {
            Button("Export as PDF…") { export { NoteExport.exportPDF($0, title: $1) } }
                .disabled(!canExport)
            Button("Export as HTML…") {
                export { NoteExport.exportHTML($0, title: $1, isRich: selectedNote?.format == .richText) }
            }
            .disabled(!canExport)
            Divider()
            Button("Print…") { export { NoteExport.print($0, title: $1) } }
                .keyboardShortcut("p")
                .disabled(!canExport)
        }
        CommandGroup(before: .toolbar) {
            Picker("Sort Notes By", selection: Binding(get: { store.sort }, set: { store.sort = $0 })) {
                ForEach(NoteSort.allCases) { Text($0.name).tag($0) }
            }
            Divider()
            Button(showsStatusBar ? "Hide Status Bar" : "Show Status Bar") {
                showsStatusBar.toggle()
            }
            .keyboardShortcut("/")
            Button(showsMarkdownPreview ? "Hide Markdown Preview" : "Show Markdown Preview") {
                showsMarkdownPreview.toggle()
            }
            .keyboardShortcut("p", modifiers: [.command, .option])
            .disabled(selectedNote?.format != .markdown)
        }
        CommandGroup(after: .textEditing) {
            Button("Search All Notes") {
                NotificationCenter.default.post(name: .searchAllNotes, object: nil)
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            // ⌘G and ⇧⌘G stay within the open note.
            Button("Next Match in All Notes") { step(forward: true) }
                .keyboardShortcut("g", modifiers: [.command, .control])
                .disabled(!search.isActive)
            Button("Previous Match in All Notes") { step(forward: false) }
                .keyboardShortcut("g", modifiers: [.command, .control, .shift])
                .disabled(!search.isActive)
        }
    }
}
