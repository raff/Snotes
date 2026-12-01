import SnotesCore
import SwiftUI

@main
struct SnotesApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Snotes", id: "main") {
            ContentView(editors: delegate.editors)
                .environment(delegate.store)
                .frame(minWidth: 600, minHeight: 360)
        }
        .defaultSize(width: 1000, height: 700)
        .commands {
            NoteCommands(store: delegate.store, editors: delegate.editors)
        }

        Settings {
            SettingsView()
                .environment(delegate.store)
        }
    }
}

extension NoteStore {
    /// Creates a note and puts the cursor in it.
    func newNote(focusing editors: EditorPool) {
        if let document = newNote() {
            editors.focusWhenShown(document)
        }
    }
}
