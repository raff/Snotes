import AppKit
import SnotesCore
import SwiftUI

struct NoteDetailView: View {
    @Environment(NoteStore.self) private var store
    @Environment(FileViewer.self) private var viewer
    let editors: EditorPool
    @Binding var noteToRename: Note.ID?
    /// How far the pane's content has been moved right, so the title can follow.
    let leadingInset: CGFloat
    @AppStorage(PreferenceKey.fontFamily) private var fontFamily = EditorStyle.systemMonospaced
    @AppStorage(PreferenceKey.fontSize) private var fontSize = EditorStyle.defaultFontSize
    @AppStorage(PreferenceKey.tabWidth) private var tabWidth = EditorStyle.defaultTabWidth
    @AppStorage(PreferenceKey.allFonts) private var allFonts = false
    @AppStorage(PreferenceKey.highlightsCurrentLine) private var highlightsCurrentLine = false
    @AppStorage(PreferenceKey.showsLineNumbers) private var showsLineNumbers = false
    @AppStorage(PreferenceKey.wrapsLines) private var wrapsLines = true
    @AppStorage(PreferenceKey.richFontFamily) private var richFontFamily = EditorStyle.systemMonospaced
    @AppStorage(PreferenceKey.richFontSize) private var richFontSize = EditorStyle.defaultRichFontSize
    @AppStorage(PreferenceKey.showsStatusBar) private var showsStatusBar = true
    @AppStorage(PreferenceKey.showsFormatBar) private var showsFormatBar = true
    @AppStorage(PreferenceKey.markdownPanes) private var markdownPanes = MarkdownPanes.both

    @AppStorage(PreferenceKey.paneColor) private var paneColor = PaneTint.unset

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        if let document = store.selectedDocument {
            let id = document.url.lastPathComponent
            let isMarkdown = NoteFormat(fileExtension: document.url.pathExtension) == .markdown
            let title = store.notes.first { $0.id == id }?.title
                ?? Note.title(forFilename: id)
            VStack(spacing: 0) {
                NoticeBars(document: document)
                switch document.content {
                case .text:
                    if document.isRich && showsFormatBar {
                        FormatBar(
                            textView: { editors.textView(for: document) },
                            state: editors.status(for: document).format
                        )
                    }
                    let style = EditorStyle(
                        fontFamily: fontFamily,
                        fontSize: fontSize,
                        allFonts: allFonts,
                        highlightsCurrentLine: highlightsCurrentLine,
                        showsLineNumbers: showsLineNumbers,
                        wrapsLines: wrapsLines,
                        richFontFamily: richFontFamily,
                        richFontSize: richFontSize,
                        tabWidth: tabWidth
                    )
                    let editor = EditorView(
                        editors: editors,
                        document: document,
                        revision: document.revision,
                        isLocked: document.isLockedForMissingFonts,
                        style: style
                    )
                    if isMarkdown {
                        MarkdownSplitView(
                            editors: editors,
                            document: document,
                            revision: document.revision,
                            isLocked: document.isLockedForMissingFonts,
                            style: style,
                            panes: markdownPanes
                        )
                    } else {
                        editor
                    }
                    if showsStatusBar {
                        StatusBar(status: editors.status(for: document))
                    }
                case .downloading:
                    ProgressView("Downloading from iCloud…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .unavailable(let reason):
                    ContentUnavailableView {
                        Label("Cannot Edit This File", systemImage: "doc.questionmark")
                    } description: {
                        Text(reason)
                    } actions: {
                        Button("Try Again") { document.reloadIfClean() }
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([document.url])
                        }
                    }
                }
            }
            .toolbar {
                if isMarkdown {
                    if #available(macOS 26, *) {
                        ToolbarSpacer(.flexible, placement: .primaryAction)
                        // On a colored title bar the system's glass circle comes
                        // out white, under a white icon.
                        ToolbarItem(placement: .primaryAction) { panesButton }
                            .sharedBackgroundVisibility(
                                paneColor == PaneTint.unset ? .automatic : .hidden
                            )
                    } else {
                        ToolbarItem(placement: .primaryAction) { panesButton }
                    }
                }
            }
            .editableWindowTitle(title) {
                TitleField(
                    noteID: id,
                    title: title,
                    noteToRename: $noteToRename,
                    rename: { store.rename($0, to: $1) },
                    done: { editors.focus(document) }
                )
                .frame(minWidth: 120, idealWidth: 360, maxWidth: 360)
                .padding(.leading, leadingInset)
            }
        } else if let file = viewer.file, store.selection == nil {
            FileView(file: file, leadingInset: leadingInset)
        } else {
            ContentUnavailableView("No Note Selected", systemImage: "doc.text")
                .navigationTitle("Snotes")
        }
    }

    private var panesButton: some View {
        Button { markdownPanes = markdownPanes.next } label: {
            if paneColor == PaneTint.unset {
                Image(systemName: "sidebar.right")
            } else {
                // Without its glass circle the button keeps the theme's color,
                // not the title bar's.
                Image(systemName: "sidebar.right")
                    .foregroundStyle(
                        PaneTint(rgb: paneColor).titleBarText(in: colorScheme, active: activeState)
                    )
            }
        }
        .help(markdownPanes.next.command)
    }
}

extension View {
    /// Shows `field` in the toolbar in place of the window's title text. The
    /// window keeps its name for the Window menu and Mission Control.
    @ViewBuilder
    func editableWindowTitle(_ title: String, @ViewBuilder field: () -> some View) -> some View {
        let field = field()
        if #available(macOS 26, *) {
            navigationTitle(title)
                .toolbar(removing: .title)
                .toolbar {
                    // Without a button-like background, it reads as a title.
                    ToolbarItem(placement: .navigation) { field }
                        .sharedBackgroundVisibility(.hidden)
                }
        } else if #available(macOS 15, *) {
            navigationTitle(title)
                .toolbar(removing: .title)
                .toolbar { ToolbarItem(placement: .navigation) { field } }
        } else {
            navigationTitle("")
                .toolbar { ToolbarItem(placement: .navigation) { field } }
        }
    }
}

private struct NoticeBars: View {
    let document: NoteDocument

    var body: some View {
        if let error = document.saveError {
            bar("Not saved. Retrying. \(error)", color: .red) {
                Button("Save Now") { document.save() }
            }
        }
        if document.isLockedForMissingFonts {
            bar(
                "This note uses fonts that are not installed on this Mac: "
                    + document.missingFonts.joined(separator: ", ")
                    + ". Editing replaces them with similar ones, on all your Macs.",
                color: .orange
            ) {
                Button("Edit Anyway") { document.acceptsFontLoss = true }
            }
        }
        if let conflict = document.conflict {
            bar(message(for: conflict), color: .yellow) {
                Button("OK") { document.conflict = nil }
            }
        }
    }

    private func message(for conflict: NoteDocument.ConflictNotice) -> String {
        switch conflict.origin {
        case .thisMac:
            "This note changed elsewhere. Your version was saved as “\(conflict.copyName)”."
        case .iCloud:
            "iCloud had two versions of this note. The other was saved as “\(conflict.copyName)”."
        }
    }

    private func bar(
        _ message: String,
        color: Color,
        @ViewBuilder action: () -> some View
    ) -> some View {
        HStack {
            Text(message).textSelection(.enabled)
            Spacer()
            action()
        }
        .padding(8)
        .background(color.opacity(0.25))
    }
}
