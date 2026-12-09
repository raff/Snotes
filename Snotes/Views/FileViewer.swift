import AppKit
import SnotesCore
import SwiftUI
import UniformTypeIdentifiers

/// A file from outside the notes, shown read only where a note would be.
/// Nothing here writes to the file.
@MainActor
@Observable
final class FileViewer {
    struct File {
        enum Content {
            case markdown(String)
            case text(NSAttributedString)
        }

        let url: URL
        let content: Content
    }

    /// Listed above the notes until another is opened or the app quits, and
    /// shown while no note is selected.
    var file: File?
    /// The note to go back to when the file is closed.
    var returnTo: Note.ID?
    /// Counts the files shown, so that the list can take the keyboard each time.
    private(set) var timesShown = 0

    func close(in store: NoteStore) {
        file = nil
        if store.selection == nil, store.notes.contains(where: { $0.id == returnTo }) {
            store.selection = returnTo
        }
    }

    func showWithPanel(in store: NoteStore) {
        let panel = NSOpenPanel()
        panel.message = "Choose a text file to view"
        if panel.runModal() == .OK, let url = panel.url { show(url, in: store) }
    }

    /// Opening a file again reads it again.
    func show(_ url: URL, in store: NoteStore) {
        // Before the window does, which would select the last note over the file.
        if store.state == .loading { store.open() }
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        // One of the notes is opened as itself.
        if case .ready(let folder) = store.state,
           url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL,
           store.notes.contains(where: { $0.id == url.lastPathComponent }) {
            store.selection = url.lastPathComponent
            return
        }
        do {
            file = File(url: url, content: try Self.read(url))
            returnTo = store.selection ?? returnTo
            store.selection = nil
            timesShown += 1
        } catch {
            store.errorMessage = error.localizedDescription
        }
    }

    private static func read(_ url: URL) throws -> File.Content {
        let data = try Data(contentsOf: url)
        let format = NoteFormat(fileExtension: url.pathExtension)
        if format == .richText {
            return .text(try NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            ))
        }
        guard !data.contains(0), let string = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding, userInfo: [NSURLErrorKey: url])
        }
        if format == .markdown { return .markdown(string) }
        return .text(NSAttributedString(string: string, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: EditorStyle.defaultFontSize, weight: .regular),
            .foregroundColor: NSColor.textColor,
        ]))
    }

    /// macOS may ask the user to confirm.
    static func becomeDefault() async {
        guard let markdown = UTType("net.daringfireball.markdown") else { return }
        do {
            try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: markdown)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

struct FileView: View {
    @Environment(NoteStore.self) private var store
    @Environment(NoteSearch.self) private var search
    @AppStorage(PreferenceKey.fontSize) private var fontSize = EditorStyle.defaultFontSize
    @AppStorage(PreferenceKey.paneColor) private var paneColor = PaneTint.unset
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlActiveState) private var activeState
    let file: FileViewer.File
    /// As for a note's title.
    let leadingInset: CGFloat

    private var title: String { "\(file.url.lastPathComponent) [Read Only]" }

    /// Nil on the system's own title bar, which colors its content itself.
    private var barText: Color? {
        let tint = PaneTint(rgb: paneColor)
        return tint.isDefault ? nil : tint.titleBarText(in: colorScheme, active: activeState)
    }

    /// In light mode the system's glass on a colored bar is white, under white
    /// text, so the button then goes without it.
    private var plainButtonText: Color? {
        colorScheme == .light ? barText : nil
    }

    var body: some View {
        Group {
            switch file.content {
            case .markdown(let text):
                WebPreview(
                    text: text,
                    fontSize: fontSize,
                    editorScroll: nil,
                    textView: { nil },
                    runsFilters: false
                )
            case .text(let text):
                ReadOnlyText(text: text)
            }
        }
        // Another file starts at its top.
        .id(file.url)
        // The system's own title does not take a chosen title bar color.
        .editableWindowTitle(title) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(barText ?? .primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 360, alignment: .leading)
                .padding(.leading, leadingInset)
        }
        .toolbar {
            if #available(macOS 26, *) {
                ToolbarSpacer(.flexible, placement: .primaryAction)
                ToolbarItem(placement: .primaryAction) { importButton }
                    .sharedBackgroundVisibility(plainButtonText == nil ? .automatic : .hidden)
            } else {
                ToolbarItem(placement: .primaryAction) { importButton }
            }
        }
    }

    private var importButton: some View {
        Button {
            search.query = ""
            store.importDropped([file.url], copyWithoutAsking: true)
        } label: {
            if let plainButtonText {
                Text("Import to Notes").foregroundStyle(plainButtonText)
            } else {
                Text("Import to Notes")
            }
        }
        .help("Copy this file into your notes")
    }
}

private struct ReadOnlyText: NSViewRepresentable {
    let text: NSAttributedString

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.usesFindBar = true
            view.textContainerInset = NSSize(width: 8, height: 8)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let storage = (scroll.documentView as? NSTextView)?.textStorage,
              !storage.isEqual(to: text) else { return }
        storage.setAttributedString(text)
    }
}
