import AppKit
import WebKit

/// A Markdown note rendered as the preview shows it, for saving or printing. It
/// uses the preview's own page, in a web view that is never on screen.
@MainActor
final class MarkdownExport: NSObject, WKNavigationDelegate {
    private let web: WKWebView
    /// Gives the web view somewhere to lay the page out.
    private let window: NSWindow
    private var loading: CheckedContinuation<Void, any Error>?
    private var printing: CheckedContinuation<Bool, Never>?

    /// - Parameter width: of the page's text, in points.
    private init(width: CGFloat) {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(PreviewResources(), forURLScheme: PreviewResources.scheme)
        let frame = NSRect(x: 0, y: 0, width: width, height: 800)
        web = WKWebView(frame: frame, configuration: configuration)
        window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
        super.init()
        window.isReleasedWhenClosed = false
        window.contentView = web
        // Paper is white whatever the theme.
        web.appearance = NSAppearance(named: .aqua)
        web.navigationDelegate = self
    }

    static func rendered(_ markdown: String, width: CGFloat) async throws -> MarkdownExport {
        let export = MarkdownExport(width: width)
        try await export.render(markdown)
        return export
    }

    private func render(_ markdown: String) async throws {
        try await withCheckedThrowingContinuation { continuation in
            loading = continuation
            web.load(URLRequest(url: PreviewResources.pageURL))
        }
        // Waits for images and fonts, but not for ever for one that stalls.
        _ = try await web.callAsyncJavaScript("""
            render(text);
            document.body.offsetHeight;
            const images = [...document.images].map((image) => image.complete
                ? null : new Promise((done) => { image.onload = image.onerror = done; }));
            const ready = Promise.all(images).then(() => document.fonts.ready);
            await Promise.race([ready, new Promise((done) => setTimeout(done, 10000))]);
            """, arguments: ["text": markdown], contentWorld: .page)
    }

    // MARK: HTML

    /// A page that needs no other files: the styles, and the fonts for any
    /// math, are inside it. It is light, like paper, whatever the reader's
    /// theme. As in the preview, no script in it can run.
    func html(title: String) async throws -> Data {
        let body = try await web.callAsyncJavaScript(
            "return document.getElementById('out').innerHTML;", contentWorld: .page
        ) as? String ?? ""
        // GitHub's stylesheet picks its colors by the reader's theme: keep the
        // light ones only.
        let github = try Self.style("lib/github-markdown.css")
            .replacingOccurrences(of: "(prefers-color-scheme: dark)", with: "not all")
            .replacingOccurrences(of: "(prefers-color-scheme: light)", with: "all")
        var styles = [
            github,
            try Self.style("lib/hl-github.css"),
            try Self.style("preview.css"),
            "html { background: white; }",
            ".markdown-body { max-width: 900px; margin: 0 auto; }",
        ]
        if body.contains("class=\"katex") { styles.append(try Self.mathStyle()) }
        let escapedTitle = title
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
        let page = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="color-scheme" content="light">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; font-src data:; img-src https: data:">
        <title>\(escapedTitle)</title>
        <style>
        \(styles.joined(separator: "\n"))
        </style>
        </head>
        <body>
        <article class="markdown-body">
        \(body)</article>
        </body>
        </html>

        """
        return Data(page.utf8)
    }

    private static func resource(_ path: String) throws -> Data {
        guard let directory = Bundle.main.url(forResource: "Preview", withExtension: nil) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: directory.appending(path: path))
    }

    private static func style(_ path: String) throws -> String {
        String(decoding: try resource(path), as: UTF8.self)
    }

    /// KaTeX's stylesheet with its fonts written into it.
    private static func mathStyle() throws -> String {
        var css = try style("lib/katex.min.css")
        let source = /src:url\(fonts\/([A-Za-z0-9_-]+\.woff2)\)[^}]*/
        for match in css.matches(of: source).reversed() {
            let font = try resource("lib/fonts/\(match.1)").base64EncodedString()
            css.replaceSubrange(match.range, with: "src:url(data:font/woff2;base64,\(font)) format(\"woff2\")")
        }
        return css
    }

    // MARK: Paper

    /// Prints, or saves a PDF, as `info` says.
    /// - Returns: false if it was cancelled or failed.
    func print(info: NSPrintInfo, title: String, showsPanel: Bool) async throws -> Bool {
        // Colored backgrounds (code, table rows) are left out unless asked
        // for, and what scrolls on screen would be cut off.
        _ = try await web.callAsyncJavaScript("""
            const style = document.createElement('style');
            style.textContent = `
                * { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
                .markdown-body { padding: 0; }
                .markdown-body pre, .markdown-body pre code { white-space: pre-wrap; overflow-wrap: anywhere; }
                pre, tr, img, h1, h2, h3, h4 { break-inside: avoid; }
                h1, h2, h3, h4 { break-after: avoid; }`;
            document.head.append(style);
            """, contentWorld: .page)
        let operation = web.printOperation(with: info)
        operation.jobTitle = title
        operation.showsPrintPanel = showsPanel
        operation.showsProgressPanel = showsPanel
        operation.view?.frame = web.bounds
        // A web view prints blank pages, or never finishes, with `run()`.
        return await withCheckedContinuation { continuation in
            printing = continuation
            operation.runModal(
                for: NSApp.mainWindow ?? window,
                delegate: self,
                didRun: #selector(printOperationDidRun(_:success:contextInfo:)),
                contextInfo: nil
            )
        }
    }

    /// Called on the thread that did the printing, not the main one.
    @objc nonisolated private func printOperationDidRun(
        _ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?
    ) {
        Task { @MainActor in
            printing?.resume(returning: success)
            printing = nil
        }
    }

    // MARK: Loading

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finishLoading(.success(()))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        finishLoading(.failure(error))
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: any Error
    ) {
        finishLoading(.failure(error))
    }

    private func finishLoading(_ result: Result<Void, any Error>) {
        loading?.resume(with: result)
        loading = nil
    }
}
