import AppKit
import SnotesCore

/// Owns the app's state and saves it whenever the app may be about to lose it.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = NoteStore(watchesFolder: true)
    let editors = EditorPool()
    let viewer = FileViewer()
    private(set) lazy var search = NoteSearch(store: store)

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppTheme.saved.apply()
        // Starts asking for the shell's PATH, so the first filter need not wait.
        _ = FilterSettings.shellPath
        let center = NotificationCenter.default
        for name in [NSApplication.didResignActiveNotification, NSWindow.didResignKeyNotification] {
            center.addObserver(self, selector: #selector(saveNow), name: name, object: nil)
        }
        center.addObserver(
            self,
            selector: #selector(windowWillClose),
            name: NSWindow.willCloseNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(saveNow),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )
    }

    /// Files opened from the Finder, the Dock or `open`.
    func application(_ application: NSApplication, open urls: [URL]) {
        // One note pane, so one file.
        if let url = urls.last { viewer.show(url, in: store) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        sender.windows.forEach(endFieldEditing)
        editors.rememberPositions()
        if store.saveAll() { return .terminateNow }

        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Some notes could not be saved"
        alert.informativeText = """
            \(store.unsavedFilenames.joined(separator: "\n"))

            If you quit now, the unsaved changes will be lost.
            """
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit Anyway").hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    /// Closing the window only puts it away: the Dock icon brings it back.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Leaving a title field applies the rename that was being typed.
    private func endFieldEditing(in window: NSWindow) {
        if (window.firstResponder as? NSTextView)?.isFieldEditor == true {
            window.makeFirstResponder(nil)
        }
    }

    @objc private func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow { endFieldEditing(in: window) }
        saveNow()
    }

    @objc private func saveNow() {
        editors.rememberPositions()
        store.saveAll()
    }
}
