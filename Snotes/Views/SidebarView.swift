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
        List(selection: selection) {
            // Favorites lead the list. Their order can be changed only when all
            // of them are shown.
            let favorites = search.isActive ? 0 : store.favoriteNotes.count
            ForEach(rows.prefix(favorites)) { noteRow($0) }
                .onMove(perform: moveFavorites)
            if favorites > 0 && favorites < rows.count {
                // A row of its own: a Divider here would be hard to space.
                Color(nsColor: .separatorColor)
                    .frame(height: 1)
                    .selectionDisabled()
                    .accessibilityHidden(true)
            }
            ForEach(rows.dropFirst(favorites)) { noteRow($0) }
        }
        .contextMenu(forSelectionType: Note.ID.self) { ids in
            if let id = ids.first {
                // Shortcuts are shown here as a reminder; the File menu's items
                // act on them.
                Button(store.isFavorite(id) ? "Remove from Favorites" : "Add to Favorites") {
                    store.setFavorite(id, !store.isFavorite(id))
                }
                .keyboardShortcut(.toggleFavorite)
                if store.isFavorite(id) && !search.isActive {
                    Button("Move Up") { store.moveFavorite(id, by: -1) }
                        .keyboardShortcut(.moveFavoriteUp)
                        .disabled(!store.canMoveFavorite(id, by: -1))
                    Button("Move Down") { store.moveFavorite(id, by: 1) }
                        .keyboardShortcut(.moveFavoriteDown)
                        .disabled(!store.canMoveFavorite(id, by: 1))
                }
                Divider()
                Button("Rename") { rename(id) }
                let note = store.notes.first { $0.id == id }
                let format = note?.format
                Menu("Convert to") {
                    Button("Plain Note") { store.convert(id, to: .plainText, editors: editors) }
                        .disabled(format == .plainText)
                    Button("Rich Note") { store.convert(id, to: .richText, editors: editors) }
                        .disabled(format == .richText)
                    Button("Markdown Note") { store.convert(id, to: .markdown, editors: editors) }
                        .disabled(format == .markdown)
                }
                .disabled(note?.canConvert != true)
                Button("Move to Trash") { store.moveToTrash(id) }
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
        .overlay { emptyListMessage }
        .safeAreaInset(edge: .top, spacing: 0) { searchField }
        .safeAreaInset(edge: .bottom, spacing: 0) { notDownloadedNotice }
        .onChange(of: store.notes) { search.update() }
        // A half-typed query must not become the text that Find looks for.
        .onChange(of: search.query) { reveal(forFind: false) }
        .onChange(of: search.isRegex) { reveal(forFind: false) }
        .onChange(of: store.selection) { reveal(forFind: true) }
    }

    @ViewBuilder private var emptyListMessage: some View {
        if search.isActive {
            if search.results.isEmpty {
                Text(emptyResultsMessage).foregroundStyle(.secondary)
            }
        } else if store.notes.isEmpty {
            Text("No Notes").foregroundStyle(.secondary)
        }
    }

    private var searchField: some View {
        @Bindable var search = search
        return SearchField(
            query: $search.query,
            isRegex: $search.isRegex,
            wantsFocus: $wantsSearchFocus,
            move: move,
            submit: submit,
            cancel: focusEditor
        )
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }

    @ViewBuilder private var notDownloadedNotice: some View {
        if search.isActive && search.notDownloadedCount > 0 {
            Text("Not downloaded from iCloud, so searched by title only: \(search.notDownloadedCount)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(8)
        }
    }

    private var emptyResultsMessage: String {
        if let error = search.patternError { return error }
        return search.isSearching ? "Searching…" : "No Results"
    }

    private func noteRow(_ row: Row) -> some View {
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
            if store.isFavorite(row.id) {
                Image(systemName: "star.fill")
                    .accessibilityLabel("Favorite")
            } else {
                Image(systemName: Self.icon(forFilename: row.id))
            }
        }
    }

    private static func icon(forFilename filename: String) -> String {
        switch NoteFormat(fileExtension: (filename as NSString).pathExtension) {
        case .richText: "doc.richtext"
        case .markdown: "m.square"
        case .plainText: "doc.text"
        }
    }

    /// Applies a drag within the favorites.
    private func moveFavorites(from source: IndexSet, to destination: Int) {
        let shown = store.favoriteNotes.map(\.id)
        guard let index = source.first, shown.indices.contains(index) else { return }
        let target = shown.indices.contains(destination) ? shown[destination] : nil
        store.moveFavorite(shown[index], before: target)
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
        guard search.isActive, let matcher = search.matcher,
              let document = store.selectedDocument else {
            editors.cancelReveal()
            return
        }
        editors.reveal(matcher, in: document, forFind: forFind)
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
        let move = { (offset: Int) -> (() -> Void)? in
            guard !search.isActive, store.canMoveFavorite(id, by: offset) else { return nil }
            return { store.moveFavorite(id, by: offset) }
        }
        return NoteActions(
            rename: { rename(id) },
            moveToTrash: { store.moveToTrash(id) },
            isFavorite: store.isFavorite(id),
            toggleFavorite: { store.setFavorite(id, !store.isFavorite(id)) },
            moveUp: move(-1),
            moveDown: move(1)
        )
    }

    private func rename(_ id: Note.ID) {
        store.selection = id
        noteToRename = id
    }
}
