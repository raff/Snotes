import AppKit
import SnotesCore
import SwiftUI

struct SidebarView: View {
    @Environment(NoteStore.self) private var store
    @Binding var noteToRename: Note.ID?

    var body: some View {
        @Bindable var store = store
        List(store.notes, selection: $store.selection) { note in
            Label(note.title, systemImage: "doc.text")
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .contextMenu(forSelectionType: Note.ID.self) { ids in
            if let id = ids.first {
                Button("Rename") { rename(id) }
                Button("Move to Trash") { store.moveToTrash(id) }
                Divider()
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting(
                        store.notes.filter { ids.contains($0.id) }.map(\.url)
                    )
                }
            }
        }
        .onKeyPress(.return) {
            guard let id = store.selection else { return .ignored }
            rename(id)
            return .handled
        }
        .focusedValue(\.noteActions, actions)
        .overlay {
            if store.notes.isEmpty {
                Text("No Notes").foregroundStyle(.secondary)
            }
        }
    }

    private var actions: NoteActions? {
        guard let id = store.selection else { return nil }
        return NoteActions(
            rename: { rename(id) },
            moveToTrash: { store.moveToTrash(id) }
        )
    }

    private func rename(_ id: Note.ID) {
        store.selection = id
        noteToRename = id
    }
}
