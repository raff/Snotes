import AppKit
import SnotesCore

/// Owns the app's state and saves it whenever the app may be about to lose it.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = NoteStore(watchesFolder: true)
    let editors = EditorPool()
    private(set) lazy var search = NoteSearch(store: store)

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppTheme.saved.apply()
        // Starts asking for the shell's PATH, so the first filter need not wait.
        _ = FilterSettings.shellPath
        let center = NotificationCenter.default
        for name in [NSApplication.didResignActiveNotification, NSWindow.didResignKeyNotification] {
            center.addObserver(self, selector: #selector(saveNow), name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(saveNow),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Leaving a title field applies the rename that was being typed.
        for window in sender.windows
        where (window.firstResponder as? NSTextView)?.isFieldEditor == true {
            window.makeFirstResponder(nil)
        }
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

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    @objc private func saveNow() {
        editors.rememberPositions()
        store.saveAll()
    }
}
