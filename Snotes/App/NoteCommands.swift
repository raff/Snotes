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
    static let closeFile = KeyboardShortcut("w", modifiers: [.command, .shift])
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
    let viewer: FileViewer
    @FocusedValue(\.noteActions) private var actions
    @Environment(\.openWindow) private var openWindow
    @AppStorage(PreferenceKey.showsStatusBar) private var showsStatusBar = true
    @AppStorage(PreferenceKey.wrapsLines) private var wrapsLines = true
    @AppStorage(PreferenceKey.showsLineNumbers) private var showsLineNumbers = false
    @AppStorage(PreferenceKey.showsFormatBar) private var showsFormatBar = true
    @AppStorage(PreferenceKey.markdownPanes) private var markdownPanes = MarkdownPanes.both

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

    /// For the commands that make a note, which should not happen out of sight
    /// after the window was closed.
    private func showWindow() {
        openWindow(id: SnotesApp.mainWindowID)
    }

    private var isFolderReady: Bool {
        if case .ready = store.state { true } else { false }
    }

    private var canExport: Bool {
        selectedNote != nil && store.selectedDocument?.content == .text
    }

    private enum Output { case pdf, html, printer }

    private func export(to output: Output) {
        guard let note = selectedNote, let document = store.selectedDocument else { return }
        let view = editors.textView(for: document)
        if note.format == .markdown {
            let markdown = view?.string ?? document.text
            switch output {
            case .pdf: NoteExport.exportMarkdownPDF(markdown, title: note.title)
            case .html: NoteExport.exportMarkdownHTML(markdown, title: note.title)
            case .printer: NoteExport.printMarkdown(markdown, title: note.title)
            }
            return
        }
        let text = NoteExport.content(of: document, in: view)
        switch output {
        case .pdf: NoteExport.exportPDF(text, title: note.title)
        case .html: NoteExport.exportHTML(text, title: note.title, isRich: note.format == .richText)
        case .printer: NoteExport.print(text, title: note.title)
        }
    }

    private var selectedNote: Note? {
        store.notes.first { $0.id == store.selection }
    }

    /// For the commands that only a rich note has a use for.
    private var isRichNoteOpen: Bool {
        selectedNote?.format == .richText && store.selectedDocument?.content == .text
    }

    private var hasText: Bool {
        selectedNote != nil && store.selectedDocument?.content == .text
    }

    private var hasSelection: Bool {
        guard let document = store.selectedDocument, document.content == .text else { return false }
        return editors.status(for: document).hasSelection
    }

    private func showCodingPanel() {
        guard let document = store.selectedDocument,
              let view = editors.textView(for: document) else { return }
        CodingPanel.show(selectionOf: view)
    }

    private func evaluateSelection() {
        guard let document = store.selectedDocument,
              let view = editors.textView(for: document) else { return }
        (view as? NoteTextView)?.evaluateSelection(nil)
    }

    private func convertSelectedNote(to format: NoteFormat) {
        guard let id = store.selection else { return }
        store.convert(id, to: format, editors: editors)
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
                showWindow()
                // An empty note matches no search, so would not be listed.
                search.query = ""
                store.newNote(focusing: editors)
            }
            .keyboardShortcut("n")
            Button("Open…") {
                showWindow()
                viewer.showWithPanel(in: store)
            }
            .keyboardShortcut("o")
            Button("Close File") { viewer.close(in: store) }
                .keyboardShortcut(.closeFile)
                .disabled(viewer.file == nil)
            // Each format has a fixed shortcut, whichever one New Note makes.
            ForEach(NoteFormat.allCases, id: \.self) { format in
                Button("New \(format.menuName) Note") {
                    showWindow()
                    search.query = ""
                    store.newNote(format: format, focusing: editors)
                }
                .keyboardShortcut(format.newNoteShortcut)
            }
            Button("New from Clipboard") {
                showWindow()
                search.query = ""
                store.newNoteFromClipboard(focusing: editors)
            }
            .keyboardShortcut("v", modifiers: [.command, .control])
            Menu("Convert to") {
                Button("Plain Note") { convertSelectedNote(to: .plainText) }
                    .disabled(selectedNote?.format == .plainText)
                Button("Rich Note") { convertSelectedNote(to: .richText) }
                    .disabled(selectedNote?.format == .richText)
                Button("Markdown Note") { convertSelectedNote(to: .markdown) }
                    .disabled(selectedNote?.format == .markdown)
            }
            .disabled(selectedNote?.canConvert != true || store.selectedDocument?.content != .text)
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
            // Elsewhere it would be the same as Paste.
            .disabled(!isRichNoteOpen)
            Divider()
            Button("Encode/Decode Selection…") { showCodingPanel() }
                .keyboardShortcut("e", modifiers: [.command, .control])
                .disabled(!hasSelection)
            Button("Evaluate Selection") { evaluateSelection() }
                .keyboardShortcut("=", modifiers: [.command, .control])
                .disabled(!hasText || isRichNoteOpen)
            Button("Filter…") { NotificationCenter.default.post(name: .runFilter, object: false) }
                .keyboardShortcut("k", modifiers: [.command, .control])
                // Replacing would lose a rich note's formatting.
                .disabled(!hasText || isRichNoteOpen)
            Button("Filter into New Note…") { NotificationCenter.default.post(name: .runFilter, object: true) }
                .keyboardShortcut("k", modifiers: [.command, .option])
                .disabled(!hasText)
        }
        CommandMenu("Format") {
            Group {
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
            .disabled(!isRichNoteOpen)
        }
        CommandGroup(replacing: .printItem) {
            Button("Import…") {
                showWindow()
                // As for a new note: a search could leave it out of the list.
                search.query = ""
                store.importWithPanel()
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])
            .disabled(!isFolderReady)
            Button("Export…") {
                if let note = selectedNote { store.exportWithPanel(note) }
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(!canExport)
            Button("Export as PDF…") { export(to: .pdf) }
                .keyboardShortcut("e", modifiers: [.command, .option])
                .disabled(!canExport)
            Button("Export as HTML…") { export(to: .html) }
                .keyboardShortcut("e", modifiers: [.command, .option, .shift])
            .disabled(!canExport)
            Divider()
            Button("Print…") { export(to: .printer) }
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
            Group {
                Toggle("Show Line Numbers", isOn: $showsLineNumbers)
                    .keyboardShortcut("l", modifiers: [.command, .control])
                Toggle("Wrap Lines", isOn: $wrapsLines)
                    .keyboardShortcut("w", modifiers: [.command, .control])
            }
            // Rich notes have no line numbers and always wrap.
            .disabled(selectedNote == nil || selectedNote?.format == .richText)
            Button(markdownPanes.next.command) {
                markdownPanes = markdownPanes.next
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

extension NoteStore {
    /// Turns a note into one of another format. The original goes to the Trash.
    /// Plain and Markdown notes are both plain text, so only a rich note loses
    /// anything, and asks first.
    func convert(_ id: Note.ID, to format: NoteFormat, editors: EditorPool) {
        guard let note = notes.first(where: { $0.id == id }), note.format != format else { return }
        // The note's text is in its document, which a selected note has.
        if selection != id { selection = id }
        guard let document = selectedDocument, document.content == .text else { return }
        let view = editors.textView(for: document)
        if format == .richText {
            let text = view?.string ?? document.text
            convert(id, to: .richText, contents: NoteConversion.richData(from: text, font: EditorStyle.savedRichFont))
            return
        }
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
        convert(id, to: format, contents: Data(text.utf8))
    }
}

private extension NoteFormat {
    /// ⌃⌘P, ⌃⌘R and ⌃⌘M.
    var newNoteShortcut: KeyboardShortcut {
        let key: KeyEquivalent = switch self {
        case .plainText: "p"
        case .richText: "r"
        case .markdown: "m"
        }
        return KeyboardShortcut(key, modifiers: [.command, .control])
    }

    /// "Plain", "Rich" or "Markdown", for menu titles.
    var menuName: String {
        switch self {
        case .plainText: "Plain"
        case .richText: "Rich"
        case .markdown: "Markdown"
        }
    }
}
