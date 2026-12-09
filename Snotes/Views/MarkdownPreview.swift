import AppKit
import SnotesCore
import SwiftUI
import WebKit

/// The rendered version of a Markdown note, shown beside its editor. It follows
/// the editor as text is typed and as it scrolls.
struct MarkdownPreview: View {
    let editors: EditorPool
    let document: NoteDocument
    let fontSize: Double

    @State private var text = ""
    @State private var hasText = false

    /// Anything that makes the preview out of date.
    private struct Trigger: Hashable {
        /// Another note keeps this view, so the note itself must count.
        let document: ObjectIdentifier
        let edits: Int
        let revision: Int
    }

    var body: some View {
        let trigger = Trigger(
            document: ObjectIdentifier(document),
            edits: editors.status(for: document).edits,
            revision: document.revision
        )
        WebPreview(
            text: text,
            fontSize: fontSize,
            editorScroll: editors.scrollView(for: document),
            textView: { editors.textView(for: document) }
        )
            .task(id: trigger) {
                // Typing is shown once it pauses, but the first time at once.
                if hasText {
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !Task.isCancelled else { return }
                }
                text = editors.textView(for: document)?.string ?? document.text
                hasText = true
            }
    }
}

struct WebPreview: NSViewRepresentable {
    let text: String
    let fontSize: Double
    let editorScroll: NSScrollView?
    /// The note's editor, which a click on a task changes.
    let textView: () -> NSTextView?
    var runsFilters = true

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PreviewWebView {
        let configuration = PreviewResources.configuration(runsFilters: runsFilters)
        configuration.userContentController.add(
            MessageForwarder(context.coordinator), name: "snotes"
        )
        let web = PreviewWebView(frame: .zero, configuration: configuration)
        // The window's own background shows through.
        web.setValue(false, forKey: "drawsBackground")
        web.navigationDelegate = context.coordinator
        context.coordinator.web = web
        web.load(URLRequest(url: PreviewResources.pageURL))
        return web
    }

    func updateNSView(_ web: PreviewWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.textView = textView
        web.coordinator = coordinator
        coordinator.show(text, fontSize: fontSize)
        coordinator.follow(editorScroll)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var web: WKWebView?
        var textView: () -> NSTextView? = { nil }
        /// Set by a change made from the preview, which then stays where it is
        /// instead of going where the editor is.
        private var keepsScroll = false
        private var isLoaded = false
        private var text: String?
        private var fontSize: Double?
        private var shownText: String?
        private var shownFontSize: Double?
        private weak var followed: NSScrollView?
        private var fraction: Double = 0

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            flush()
        }

        /// Links open in the browser; only those within the page (footnotes,
        /// "#heading") are followed here.
        func webView(
            _ webView: WKWebView,
            decidePolicyFor action: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard action.navigationType == .linkActivated, let url = action.request.url else {
                decisionHandler(.allow)
                return
            }
            if url.scheme == PreviewResources.scheme, url.path == PreviewResources.pageURL.path {
                decisionHandler(.allow)
                return
            }
            if ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                NSWorkspace.shared.open(url)
            }
            decisionHandler(.cancel)
        }

        func show(_ text: String, fontSize: Double) {
            self.text = text
            self.fontSize = fontSize
            flush()
        }

        private func flush() {
            guard isLoaded, let web else { return }
            if let fontSize, fontSize != shownFontSize {
                shownFontSize = fontSize
                web.callAsyncJavaScript("setFontSize(size)", arguments: ["size": fontSize], in: nil, in: .page, completionHandler: nil)
            }
            if let text, text != shownText {
                shownText = text
                let follows = !keepsScroll
                web.callAsyncJavaScript("await render(text, true)", arguments: ["text": text], in: nil, in: .page) { [weak self] _ in
                    // Diagrams change the page's height once drawn.
                    if follows { self?.scroll() }
                }
                if follows { scroll() }
                keepsScroll = false
            }
        }

        func receive(_ message: Any) {
            guard let message = message as? [String: Any] else { return }
            if let code = message["copy"] as? String {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(code, forType: .string)
            } else if let line = message["toggleLine"] as? Int {
                toggleTask(onLine: line)
            }
        }

        /// Checks or unchecks a task in the note, as an edit that can be undone.
        private func toggleTask(onLine line: Int) {
            // The line is that of the text shown, which typing may have left
            // behind for a moment.
            guard let view = textView(), view.isEditable, view.string == shownText,
                  let edit = view.string.taskToggle(onLine: line),
                  view.shouldChangeText(in: edit.range, replacementString: edit.replacement)
            else { return }
            view.textStorage?.replaceCharacters(in: edit.range, with: edit.replacement)
            keepsScroll = true
            view.didChangeText()
        }

        var undoManager: UndoManager? { textView()?.undoManager }

        /// Undo or Redo of the editor's text, asked for while the preview has
        /// the keyboard.
        func undo(redo: Bool) {
            guard let manager = undoManager, redo ? manager.canRedo : manager.canUndo
            else { return }
            keepsScroll = true
            if redo { manager.redo() } else { manager.undo() }
        }

        /// Moves the preview to the same relative place as the editor.
        func follow(_ editor: NSScrollView?) {
            guard let editor, editor !== followed else { return }
            if let followed {
                NotificationCenter.default.removeObserver(
                    self, name: NSView.boundsDidChangeNotification, object: followed.contentView
                )
            }
            followed = editor
            editor.contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(editorScrolled),
                name: NSView.boundsDidChangeNotification,
                object: editor.contentView
            )
            editorScrolled(nil)
        }

        @objc private func editorScrolled(_ notification: Notification?) {
            guard let editor = followed else { return }
            let range = (editor.documentView?.frame.height ?? 0) - editor.contentView.bounds.height
            let fraction = range > 0 ? min(max(editor.contentView.bounds.origin.y / range, 0), 1) : 0
            guard fraction != self.fraction else { return }
            self.fraction = fraction
            scroll()
        }

        private func scroll() {
            guard isLoaded else { return }
            web?.callAsyncJavaScript("setScroll(fraction)", arguments: ["fraction": fraction], in: nil, in: .page, completionHandler: nil)
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }
    }
}

/// After a click in the preview it has the keyboard, so Undo and Redo are passed
/// on to the editor.
final class PreviewWebView: WKWebView, NSMenuItemValidation {
    weak var coordinator: WebPreview.Coordinator?

    // A file dropped here is viewed; the web view would load it in its own way.
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        sender.files.isEmpty ? super.draggingEntered(sender) : .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        sender.files.isEmpty ? super.draggingUpdated(sender) : .copy
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        sender.files.isEmpty ? super.prepareForDragOperation(sender) : true
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let files = sender.files
        guard !files.isEmpty else { return super.performDragOperation(sender) }
        NotificationCenter.default.post(name: .viewFiles, object: files)
        return true
    }

    @objc func undo(_ sender: Any?) { coordinator?.undo(redo: false) }
    @objc func redo(_ sender: Any?) { coordinator?.undo(redo: true) }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)): coordinator?.undoManager?.canUndo ?? false
        case #selector(redo(_:)): coordinator?.undoManager?.canRedo ?? false
        default: true
        }
    }
}

/// The web view's configuration keeps its message handler, so the handler must
/// not keep the coordinator, which keeps the web view.
private final class MessageForwarder: NSObject, WKScriptMessageHandler {
    private weak var coordinator: WebPreview.Coordinator?

    init(_ coordinator: WebPreview.Coordinator) {
        self.coordinator = coordinator
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        coordinator?.receive(message.body)
    }
}
