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
        WebPreview(text: text, fontSize: fontSize, editorScroll: editors.scrollView(for: document))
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

private struct WebPreview: NSViewRepresentable {
    let text: String
    let fontSize: Double
    let editorScroll: NSScrollView?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(PreviewResources(), forURLScheme: PreviewResources.scheme)
        let web = WKWebView(frame: .zero, configuration: configuration)
        // The window's own background shows through.
        web.setValue(false, forKey: "drawsBackground")
        web.navigationDelegate = context.coordinator
        context.coordinator.web = web
        web.load(URLRequest(url: PreviewResources.pageURL))
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.show(text, fontSize: fontSize)
        coordinator.follow(editorScroll)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var web: WKWebView?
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
                web.callAsyncJavaScript("render(text)", arguments: ["text": text], in: nil, in: .page, completionHandler: nil)
                scroll()
            }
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
