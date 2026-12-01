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

    /// Goes to the next match of the search in the open note, or else in the
    /// next note of the results, wrapping around.
    private func step(forward: Bool) {
        guard search.isActive, let document = store.selectedDocument else { return }
        if editors.step(search.query, in: document, forward: forward) { return }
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
            editors.reveal(search.query, in: document, forFind: true)
        } else {
            store.selection = ids[next]
        }
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Note") {
                // An empty note matches no search, so would not be listed.
                search.query = ""
                store.newNote(focusing: editors)
            }
            .keyboardShortcut("n")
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
        CommandGroup(before: .toolbar) {
            Button(showsStatusBar ? "Hide Status Bar" : "Show Status Bar") {
                showsStatusBar.toggle()
            }
            .keyboardShortcut("/")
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
