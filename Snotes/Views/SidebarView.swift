import AppKit
import SnotesCore
import SwiftUI

struct SidebarView: View {
    @Environment(NoteStore.self) private var store

    var body: some View {
        @Bindable var store = store
        List(store.notes, selection: $store.selection) { note in
            Label(note.title, systemImage: "doc.text")
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .contextMenu(forSelectionType: Note.ID.self) { ids in
            if !ids.isEmpty {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting(
                        store.notes.filter { ids.contains($0.id) }.map(\.url)
                    )
                }
            }
        }
        .overlay {
            if store.notes.isEmpty {
                Text("No Notes").foregroundStyle(.secondary)
            }
        }
    }
}
