import Foundation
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
