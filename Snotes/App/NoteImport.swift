import AppKit
import SnotesCore
import UniformTypeIdentifiers

extension Notification.Name {
    /// Files dropped on a text view or preview; the object is their `[URL]`.
    static let viewFiles = Notification.Name("viewFiles")
}

extension NoteStore {
    /// Brings a dropped file in as a note. Asks whether to copy it or move it,
    /// unless ⌥ was down at the drop, which means copy.
    func importDropped(_ urls: [URL], copyWithoutAsking: Bool) {
        guard let url = urls.first else { return }
        guard urls.count == 1 else {
            errorMessage = "Drop one file at a time."
            return
        }
        let name = url.lastPathComponent
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true else {
            errorMessage = "“\(name)” is a folder."
            return
        }
        // Refused before asking whether to copy or move.
        if let problem = importProblem(with: url) {
            errorMessage = problem
            return
        }
        if copyWithoutAsking {
            importNote(from: url, moving: false)
            return
        }
        // After the drop has finished, so that its feedback goes away first.
        DispatchQueue.main.async {
            if case .ready(let folder) = self.state,
               url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL {
                self.importNote(from: url, moving: false)
                return
            }
            let alert = NSAlert()
            alert.messageText = "Add “\(name)” to your notes?"
            alert.informativeText = "Copy leaves the file where it is. Move puts the original in the Trash."
            alert.addButton(withTitle: "Copy")
            alert.addButton(withTitle: "Move")
            alert.addButton(withTitle: "Cancel")
            switch alert.runModal() {
            case .alertFirstButtonReturn: self.importNote(from: url, moving: false)
            case .alertSecondButtonReturn: self.importNote(from: url, moving: true)
            default: break
            }
        }
    }

    /// Asks for a file and copies it in. Unlike a drop, it never offers to
    /// move: that would be a second dialog.
    func importWithPanel() {
        let panel = NSOpenPanel()
        panel.message = "Choose a text file to add to your notes"
        panel.prompt = "Import"
        if panel.runModal() == .OK, let url = panel.url {
            importDropped([url], copyWithoutAsking: true)
        }
    }

    /// Asks where to save a copy of a note's file.
    func exportWithPanel(_ note: Note) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = note.id
        // The extension is the note's kind, so is shown.
        panel.isExtensionHidden = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            exportNote(note.id, to: url)
        }
    }

    /// Makes a note from what is on the clipboard: rich if the text there is
    /// styled, otherwise Markdown or plain by the look of it.
    func newNoteFromClipboard(focusing editors: EditorPool) {
        let pasteboard = NSPasteboard.general
        let styled: [(NSPasteboard.PasteboardType, NSAttributedString.DocumentType)] = [(.rtf, .rtf), (.html, .html)]
        if let (type, documentType) = styled.first(where: { pasteboard.data(forType: $0.0) != nil }),
           let rich = pasteboard.data(forType: type).flatMap({ Self.styledRichData($0, documentType) }) {
            newNote(format: .richText, contents: rich, focusing: editors)
        } else if let text = pasteboard.string(forType: .string), !text.isEmpty {
            newNote(format: text.looksLikeMarkdown ? .markdown : .plainText, contents: Data(text.utf8), focusing: editors)
        } else {
            errorMessage = "The clipboard has no text."
        }
    }

    /// RTF for a note from RTF or HTML data, or nil if it has no styling.
    private static func styledRichData(_ data: Data, _ type: NSAttributedString.DocumentType) -> Data? {
        let text = try? NSAttributedString(
            data: data,
            options: [.documentType: type, .characterEncoding: String.Encoding.utf8.rawValue],
            documentAttributes: nil
        )
        return text.flatMap(NoteConversion.styledRichData(from:))
    }

    /// Makes a note from text dropped on the sidebar.
    func importDroppedText(_ text: String) {
        guard !text.isEmpty else { return }
        let contents: Data
        switch NoteFormat.preferred {
        case .plainText, .markdown:
            contents = Data(text.utf8)
        case .richText:
            contents = NoteConversion.richData(from: text, font: EditorStyle.savedRichFont)
        }
        newNote(format: .preferred, contents: contents)
    }

    private func importPlainDroppedText(from provider: NSItemProvider) {
        _ = provider.loadObject(ofClass: String.self) { text, _ in
            guard let text else { return }
            Task { @MainActor in self.importDroppedText(text) }
        }
    }

    /// Handles what was dropped on the window: one file, or some text.
    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        // Files are read from the drag pasteboard, as the text view does: the
        // provider for a text file can offer only its text, losing its name.
        let files = NSPasteboard(name: .drag).readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
        if !files.isEmpty {
            importDropped(files, copyWithoutAsking: NSEvent.modifierFlags.contains(.option))
            return true
        }
        guard let provider = providers.first else { return false }
        guard providers.count == 1 else {
            errorMessage = "Drop one file at a time."
            return true
        }
        // Styled text (RTF, or HTML as from a web page) becomes a rich note.
        let styled: [(UTType, NSAttributedString.DocumentType)] = [(.rtf, .rtf), (.html, .html)]
        if let (type, documentType) = styled.first(where: { provider.hasItemConformingToTypeIdentifier($0.0.identifier) }) {
            // The provider is only used to ask for the plain text, from any thread.
            nonisolated(unsafe) let provider = provider
            provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                Task { @MainActor in
                    if let rich = data.flatMap({ Self.styledRichData($0, documentType) }) {
                        self.newNote(format: .richText, contents: rich)
                    } else {
                        self.importPlainDroppedText(from: provider)
                    }
                }
            }
            return true
        }
        if provider.canLoadObject(ofClass: String.self) {
            importPlainDroppedText(from: provider)
            return true
        }
        return false
    }
}
