import SnotesCore
import SwiftUI

@main
struct SnotesApp: App {
    static let mainWindowID = "main"

    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Snotes", id: Self.mainWindowID) {
            ContentView(editors: delegate.editors)
                .environment(delegate.store)
                .environment(delegate.search)
                .environment(delegate.viewer)
                .frame(minWidth: 600, minHeight: 360)
        }
        .defaultSize(width: 1000, height: 700)
        .commands {
            // The Edit menu's Find, spelling and text commands.
            TextEditingCommands()
            NoteCommands(
                store: delegate.store,
                search: delegate.search,
                editors: delegate.editors,
                viewer: delegate.viewer
            )
        }

        Settings {
            TabView {
                SettingsView()
                    .environment(delegate.store)
                    .tabItem { Label("General", systemImage: "gearshape") }
                NoteSettingsView()
                    .environment(delegate.store)
                    .tabItem { Label("Notes", systemImage: "note.text") }
                FilterSettingsView()
                    .tabItem { Label("Filters", systemImage: "terminal") }
            }
        }
    }
}

extension NoteStore {
    /// Creates a note and puts the cursor in it.
    /// - Parameter format: nil for the format chosen in Settings.
    func newNote(format: NoteFormat? = nil, contents: Data = Data(), focusing editors: EditorPool) {
        if let document = newNote(format: format ?? .preferred, contents: contents) {
            // A new note is to be typed in, which the preview alone does not allow.
            let defaults = UserDefaults.standard
            if defaults.string(forKey: PreferenceKey.markdownPanes) == MarkdownPanes.preview.rawValue {
                defaults.set(MarkdownPanes.both.rawValue, forKey: PreferenceKey.markdownPanes)
            }
            editors.focusWhenShown(document)
        }
    }
}
