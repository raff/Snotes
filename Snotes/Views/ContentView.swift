import AppKit
import SnotesCore
import SwiftUI

struct ContentView: View {
    @Environment(NoteStore.self) private var store
    @Environment(NoteSearch.self) private var search
    let editors: EditorPool
    @State private var noteToRename: Note.ID?
    @State private var columns = NavigationSplitViewVisibility.automatic
    @State private var wantsSearchFocus = false

    var body: some View {
        @Bindable var store = store
        content
            .alert(
                "Something Went Wrong",
                isPresented: Binding(
                    get: { store.errorMessage != nil },
                    set: { if !$0 { store.errorMessage = nil } }
                ),
                presenting: store.errorMessage
            ) { _ in } message: { Text($0) }
            .task { store.open() }
            .onChange(of: store.state) { search.query = "" }
            .onReceive(NotificationCenter.default.publisher(for: .searchAllNotes)) { _ in
                columns = .all
                wantsSearchFocus = true
            }
            .onReceive(NotificationCenter.default.publisher(
                for: NSApplication.didBecomeActiveNotification
            )) { _ in
                if store.state != .loading { store.refresh() }
            }
    }

    @ViewBuilder private var content: some View {
        switch store.state {
        case .loading:
            ProgressView()
        case .ready:
            NavigationSplitView(columnVisibility: $columns) {
                SidebarView(
                    editors: editors,
                    noteToRename: $noteToRename,
                    wantsSearchFocus: $wantsSearchFocus
                )
                    .navigationSplitViewColumnWidth(min: 180, ideal: 240, max: 400)
                    .toolbar {
                        Button("New Note", systemImage: "plus") {
                            search.query = ""
                            store.newNote(focusing: editors)
                        }
                        .help("New Note (⌘N)")
                    }
            } detail: {
                NoteDetailView(editors: editors, noteToRename: $noteToRename)
            }
        case .missingFolder(let url):
            FolderProblemView(
                title: "Notes Folder Not Found",
                message: url.path(percentEncoded: false)
            )
        case .needsLocalFolder(let url):
            FolderProblemView(
                title: "iCloud Drive Is Unavailable",
                message: "Notes can be kept on this Mac instead, in \(url.path(percentEncoded: false))",
                offersLocalFolder: true
            )
        case .failed(let reason):
            FolderProblemView(title: "Cannot Open Notes Folder", message: reason)
        }
    }
}

private struct FolderProblemView: View {
    @Environment(NoteStore.self) private var store
    let title: String
    let message: String
    var offersLocalFolder = false

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "folder.badge.questionmark")
        } description: {
            Text(message).textSelection(.enabled)
        } actions: {
            if offersLocalFolder {
                Button("Use Local Folder") { store.useLocalFolder() }
            }
            Button("Choose Folder…") { store.chooseFolderWithPanel() }
            Button("Try Again") { store.refresh() }
        }
    }
}
