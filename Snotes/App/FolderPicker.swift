import AppKit
import SnotesCore

extension NoteStore {
    /// Asks the user for a notes folder and switches to it.
    func chooseFolderWithPanel() {
        let panel = NSOpenPanel()
        panel.message = "Choose the folder that holds your notes"
        panel.prompt = "Use Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            choose(folder: url)
        }
    }
}
