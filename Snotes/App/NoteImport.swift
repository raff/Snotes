import AppKit
import SnotesCore
import UniformTypeIdentifiers

extension Notification.Name {
    /// Files dropped on the text view; `userInfo` has `urls` and `copy`.
    static let importFiles = Notification.Name("importFiles")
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

    /// Makes a note from text dropped on the sidebar.
    func importDroppedText(_ text: String) {
        guard !text.isEmpty else { return }
        let contents: Data
        switch NoteFormat.preferred {
        case .plainText:
            contents = Data(text.utf8)
        case .richText:
            let defaults = UserDefaults.standard
            let font = EditorStyle(
                richFontFamily: defaults.string(forKey: PreferenceKey.richFontFamily) ?? EditorStyle.systemMonospaced,
                richFontSize: defaults.object(forKey: PreferenceKey.richFontSize) as? Double ?? EditorStyle.defaultRichFontSize
            ).richFont
            contents = NoteConversion.richData(from: text, font: font)
        }
        newNote(format: .preferred, contents: contents)
    }

    /// Handles what was dropped on the window: one file, or some text.
    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        guard providers.count == 1 else {
            errorMessage = "Drop one file at a time."
            return true
        }
        let copyWithoutAsking = NSEvent.modifierFlags.contains(.option)
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in self.importDropped([url], copyWithoutAsking: copyWithoutAsking) }
            }
            return true
        }
        if provider.canLoadObject(ofClass: String.self) {
            _ = provider.loadObject(ofClass: String.self) { text, _ in
                guard let text else { return }
                Task { @MainActor in self.importDroppedText(text) }
            }
            return true
        }
        return false
    }
}
