import AppKit
import SnotesCore
import SwiftUI

struct ContentView: View {
    @AppStorage(PreferenceKey.paneColor) private var paneColor = PaneTint.unset
    @Environment(\.colorScheme) private var colorScheme
    @Environment(NoteStore.self) private var store
    @Environment(NoteSearch.self) private var search
    @Environment(FileViewer.self) private var viewer
    let editors: EditorPool
    @State private var noteToRename: Note.ID?
    @State private var columns = NavigationSplitViewVisibility.automatic
    @State private var wantsSearchFocus = false
    @State private var filterJob: FilterJob?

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
            // Opening a file from the Finder may have done it already.
            .task { if store.state == .loading { store.open() } }
            // Files and text dropped on the sidebar become notes. Files dropped
            // on the note's side are only viewed; its text view still inserts
            // text dropped there.
            .onDrop(of: [.fileURL, .rtf, .html, .plainText], isTargeted: nil) { store.handleDrop($0) }
            .onReceive(NotificationCenter.default.publisher(for: .viewFiles)) {
                view($0.object as? [URL] ?? [])
            }
            .onChange(of: store.state) { search.query = "" }
            .onReceive(NotificationCenter.default.publisher(for: .searchAllNotes)) { _ in
                columns = .all
                wantsSearchFocus = true
            }
            .onReceive(NotificationCenter.default.publisher(for: .runFilter)) {
                filterJob = FilterJob(store: store, editors: editors, intoNewNote: $0.object as? Bool ?? false)
            }
            .sheet(item: $filterJob) { job in
                FilterPicker(intoNewNote: job.intoNewNote) { command in
                    // An empty new note would not be listed under a search.
                    if job.intoNewNote { search.query = "" }
                    Task { await job.run(command, store: store) }
                }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: NSApplication.didBecomeActiveNotification
            )) { _ in
                if store.state != .loading { store.refresh() }
            }
    }

    /// Shows the last of some dropped files: there is one pane for them.
    @discardableResult
    private func view(_ urls: [URL]) -> Bool {
        guard let url = urls.last else { return false }
        // After the drop has finished, so that its feedback goes away first.
        DispatchQueue.main.async { viewer.show(url, in: store) }
        return true
    }

    /// The space between the sidebar and the line next to it, in light mode with
    /// the sidebar showing; otherwise there is no line.
    private var separatorInset: CGFloat {
        colorScheme == .light && columns != .detailOnly ? 6 : 0
    }

    private var tint: PaneTint { PaneTint(rgb: paneColor) }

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
                    .background { tint.color.ignoresSafeArea() }
                    .environment(\.colorScheme, tint.colorScheme(in: colorScheme))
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
                    // What the text view and preview do not cover.
                    .onDrop(of: [.fileURL], isTargeted: nil) { _ in
                        view(NSPasteboard(name: .drag).readObjects(
                            forClasses: [NSURL.self],
                            options: [.urlReadingFileURLsOnly: true]
                        ) as? [URL] ?? [])
                    }
                    .overlay(alignment: .top) {
                        if !tint.isDefault {
                            // The title bar above the note.
                            GeometryReader { area in
                                tint.color
                                    .frame(height: area.safeAreaInsets.top)
                                    .offset(y: -area.safeAreaInsets.top)
                            }
                            .allowsHitTesting(false)
                        }
                    }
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
                        // The gap before the line takes the sidebar's color, if
                        // one was chosen.
                        HStack(spacing: 0) {
                            (tint.isDefault ? Color(nsColor: .textBackgroundColor) : tint.color)
                                .frame(width: separatorInset)
                            Color(nsColor: .textBackgroundColor)
                        }
                        // Also with a color chosen, or it would show through
                        // what is clear, such as the Markdown preview.
                        .opacity(separatorInset > 0 || !tint.isDefault ? 1 : 0)
                        .ignoresSafeArea(edges: .vertical)
                    }
            }
            // With a color chosen, the system's title bar is left clear: its
            // background would cut off the top of the sidebar's outline. The
            // color there is the window's, the sidebar's and, over the note,
            // the detail column's own.
            .toolbarBackground(tint.isDefault ? .automatic : .hidden, for: .windowToolbar)
            .toolbarColorScheme(
                tint.isDefault ? nil : tint.colorScheme(in: colorScheme),
                for: .windowToolbar
            )
            .windowBackground(tint)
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

private extension View {
    /// The window's own background, which shows around the floating sidebar.
    @ViewBuilder
    func windowBackground(_ tint: PaneTint) -> some View {
        if #available(macOS 15, *) {
            containerBackground(
                tint.isDefault ? AnyShapeStyle(.windowBackground) : AnyShapeStyle(tint.color),
                for: .window
            )
        } else {
            self
        }
    }
}

private extension Color {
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
