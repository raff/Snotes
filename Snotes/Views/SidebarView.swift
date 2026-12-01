import AppKit
import SnotesCore
import SwiftUI

struct SidebarView: View {
    @Environment(NoteStore.self) private var store
    @Environment(NoteSearch.self) private var search
    let editors: EditorPool
    @Binding var noteToRename: Note.ID?
    @Binding var wantsSearchFocus: Bool

    /// A note in the list: any note, or a search result.
    private struct Row: Identifiable {
        let id: Note.ID
        let title: String
        var excerpt: Excerpt?
    }

    private var rows: [Row] {
        if search.isActive {
            search.results.map { Row(id: $0.id, title: $0.title, excerpt: $0.excerpt) }
        } else {
            store.notes.map { Row(id: $0.id, title: $0.title) }
        }
    }

    var body: some View {
        @Bindable var search = search
        List(rows, selection: selection) { row in
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let excerpt = row.excerpt {
                        excerptText(excerpt)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            } icon: {
                Image(systemName: "doc.text")
            }
        }
        .contextMenu(forSelectionType: Note.ID.self) { ids in
            if let id = ids.first {
                Button("Rename") { rename(id) }
                Button("Move to Trash") { store.moveToTrash(id) }
                    // Shown here as a reminder; the File menu's item acts on it.
                    .keyboardShortcut(.delete)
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
            if search.isActive {
                if search.results.isEmpty {
                    Text(search.isSearching ? "Searching…" : "No Results")
                        .foregroundStyle(.secondary)
                }
            } else if store.notes.isEmpty {
                Text("No Notes").foregroundStyle(.secondary)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SearchField(
                query: $search.query,
                wantsFocus: $wantsSearchFocus,
                move: move,
                submit: submit,
                cancel: focusEditor
            )
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if search.isActive && search.notDownloadedCount > 0 {
                Text("Not downloaded from iCloud, so searched by title only: \(search.notDownloadedCount)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(8)
            }
        }
        .onChange(of: store.notes) { search.update() }
        // A half-typed query must not become the text that Find looks for.
        .onChange(of: search.query) { reveal(forFind: false) }
        .onChange(of: store.selection) { reveal(forFind: true) }
    }

    private var selection: Binding<Note.ID?> {
        Binding(
            get: { store.selection },
            set: { id in
                // The list reports no selection when the open note is not among
                // the results; it stays open.
                if id == nil && search.isActive { return }
                store.selection = id
            }
        )
    }

    private func excerptText(_ excerpt: Excerpt) -> Text {
        var match = AttributedString(excerpt.match)
        match.inlinePresentationIntent = .stronglyEmphasized
        match.foregroundColor = .primary
        return Text(AttributedString(excerpt.before) + match + AttributedString(excerpt.after))
    }

    /// Highlights the search text in the open note.
    private func reveal(forFind: Bool) {
        guard search.isActive, let document = store.selectedDocument else {
            editors.cancelReveal()
            return
        }
        editors.reveal(search.query, in: document, forFind: forFind)
    }

    private func move(by offset: Int) {
        let ids = search.isActive ? search.results.map(\.id) : store.notes.map(\.id)
        guard !ids.isEmpty else { return }
        if let current = ids.firstIndex(where: { $0 == store.selection }) {
            store.selection = ids[min(max(current + offset, 0), ids.count - 1)]
        } else {
            store.selection = offset > 0 ? ids.first : ids.last
        }
    }

    private func submit() {
        guard search.isActive else { return }
        if !search.results.contains(where: { $0.id == store.selection }) {
            guard let first = search.results.first else { return }
            store.selection = first.id
        }
        reveal(forFind: true)
        focusEditor()
    }

    private func focusEditor() {
        // A newly selected note's editor appears after this update.
        DispatchQueue.main.async {
            if let document = store.selectedDocument { editors.focus(document) }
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
