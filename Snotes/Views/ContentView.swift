import AppKit
import SnotesCore
import SwiftUI

struct ContentView: View {
    @Environment(NoteStore.self) private var store
    @Environment(NoteSearch.self) private var search
    @Environment(\.colorScheme) private var colorScheme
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
            // Files and text dropped on the sidebar. The text view takes files
            // dropped on a note, and still inserts text dropped there.
            .onDrop(of: [.fileURL, .rtf, .html, .plainText], isTargeted: nil) { store.handleDrop($0) }
            .onReceive(NotificationCenter.default.publisher(for: .importFiles)) {
                if let urls = $0.userInfo?["urls"] as? [URL] {
                    store.importDropped(urls, copyWithoutAsking: $0.userInfo?["copy"] as? Bool ?? false)
                }
            }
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

    /// The space between the sidebar and the line next to it, in light mode with
    /// the sidebar showing; otherwise there is no line.
    private var separatorInset: CGFloat {
        colorScheme == .light && columns != .detailOnly ? 6 : 0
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
                    .scrollContentBackground(.hidden)
                    .background { Color.sidebarTint.ignoresSafeArea() }
                    .toolbar {
                        Button("New Note", systemImage: "plus") {
                            search.query = ""
                            store.newNote(focusing: editors)
                        }
                        .help("New Note (⌘N)")
                    }
            } detail: {
                NoteDetailView(
                    editors: editors,
                    noteToRename: $noteToRename,
                    leadingInset: separatorInset
                )
                    .padding(.leading, separatorInset)
                    .overlay(alignment: .leading) {
                        if separatorInset > 0 {
                            // Only vertically: the pane can reach under the sidebar.
                            Color.paneSeparator
                                .frame(width: 1)
                                .padding(.leading, separatorInset)
                                .ignoresSafeArea(edges: .vertical)
                        }
                    }
                    .background {
                        Color(nsColor: .textBackgroundColor)
                            .opacity(separatorInset > 0 ? 1 : 0)
                            .ignoresSafeArea(edges: .vertical)
                    }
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

private extension Color {
    /// Sets the note list apart from the editor in light mode, where both are
    /// nearly white. Much darker would hide the grey selection of an unfocused
    /// list. Dark mode is left to the system.
    static let sidebarTint = Color(nsColor: .light(NSColor(white: 0.93, alpha: 1)))
    static let paneSeparator = Color(nsColor: .light(NSColor(white: 0.68, alpha: 1)))
}

private extension NSColor {
    /// `color` in light appearances, and nothing in dark ones.
    static func light(_ color: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .clear : color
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
