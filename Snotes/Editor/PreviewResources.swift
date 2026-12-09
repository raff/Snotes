import Foundation
import SnotesCore
import WebKit

/// Serves the Markdown preview page and its libraries to the web view, from
/// the app's resources, under a URL scheme of its own. The page can then be
/// given a content security policy with a nonce made up for each web view,
/// which stops scripts in a note's own HTML from running.
@MainActor
final class PreviewResources: NSObject, WKURLSchemeHandler {
    static let scheme = "snotes-preview"
    static let pageURL = URL(string: "\(scheme)://app/index.html")!

    private let directory: URL
    private let nonce = UUID().uuidString

    /// For a web view that shows the page.
    /// - Parameter runsFilters: false for text that is not one of the notes.
    static func configuration(runsFilters: Bool = true) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(PreviewResources(), forURLScheme: scheme)
        if runsFilters {
            configuration.userContentController.addScriptMessageHandler(
                PreviewFilters(), contentWorld: .page, name: "filter"
            )
        }
        return configuration
    }

    init(directory: URL? = Bundle.main.url(forResource: "Preview", withExtension: nil)) {
        self.directory = directory ?? URL(fileURLWithPath: "/nonexistent")
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        let path = String(url.path(percentEncoded: false).drop(while: { $0 == "/" }))
        guard !path.split(separator: "/").contains(".."),
              var data = try? Data(contentsOf: directory.appending(path: path))
        else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        if path == "index.html" {
            data = Data(String(decoding: data, as: UTF8.self)
                .replacingOccurrences(of: "{{NONCE}}", with: nonce).utf8)
        }
        task.didReceive(URLResponse(
            url: url,
            mimeType: Self.mimeType(forExtension: (path as NSString).pathExtension),
            expectedContentLength: data.count,
            textEncodingName: "utf-8"
        ))
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}

    private static func mimeType(forExtension fileExtension: String) -> String {
        switch fileExtension.lowercased() {
        case "html": "text/html"
        case "js": "text/javascript"
        case "css": "text/css"
        case "woff2": "font/woff2"
        default: "application/octet-stream"
        }
    }
}

/// Runs the filter that a ```` ```!name ```` block of a note asks for. The note
/// supplies only the input: the command is the user's own, from Settings.
private final class PreviewFilters: NSObject, WKScriptMessageHandlerWithReply {
    /// By command and input, so that a block runs again only when one of them
    /// changes, and not each time the note is redrawn.
    // ponytail: output that depends on anything else (the date) stays as it
    // was; add a way to run again if that matters.
    @MainActor private static var runs: [[String]: Task<String, any Error>] = [:]

    @MainActor
    func userContentController(
        _ controller: WKUserContentController, didReceive message: WKScriptMessage
    ) async -> (Any?, String?) {
        guard let body = message.body as? [String: Any],
              let name = body["name"] as? String, let source = body["source"] as? String
        else { return (nil, "Bad request.") }
        guard let filter = Filter.forPreview(named: name, in: FilterSettings.filters) else {
            return (nil, "No filter named “\(name)” may run here. See Settings > Filters.")
        }
        let key = [filter.command, source]
        if Self.runs.count >= 100 { Self.runs = [:] }
        let run = Self.runs[key] ?? Task {
            try await FilterRunner.run(filter.command, on: source, path: FilterSettings.shellPath.value)
        }
        Self.runs[key] = run
        do {
            return (try await run.value, nil)
        } catch {
            Self.runs[key] = nil
            return (nil, error.localizedDescription)
        }
    }
}
