import SwiftUI
import WebKit

struct MarkdownPreviewView: NSViewRepresentable {
    let markdown: String
    let baseURL: URL?
    let fontSize: Double

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.webView = webView
        context.coordinator.lastMarkdown = markdown
        context.coordinator.lastFontSize = fontSize
        context.coordinator.lastBaseURL = baseURL
        let html = MarkdownMathAssets.inject(into: MarkdownRenderer.embeddingLocalImages(
            MarkdownRenderer.render(markdown, fontSize: fontSize), baseURL: baseURL))
        webView.loadHTMLString(html, baseURL: MarkdownMathAssets.shared.baseURL ?? baseURL)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.webView = webView
        guard context.coordinator.lastMarkdown != markdown
                || context.coordinator.lastFontSize != fontSize
                || context.coordinator.lastBaseURL != baseURL else { return }
        context.coordinator.lastMarkdown = markdown
        context.coordinator.lastFontSize = fontSize
        context.coordinator.lastBaseURL = baseURL
        let html = MarkdownMathAssets.inject(into: MarkdownRenderer.embeddingLocalImages(
            MarkdownRenderer.render(markdown, fontSize: fontSize), baseURL: baseURL))
        webView.loadHTMLString(html, baseURL: MarkdownMathAssets.shared.baseURL ?? baseURL)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var webView: WKWebView?
        var lastMarkdown: String?
        var lastFontSize: Double?
        var lastBaseURL: URL?

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard navigationAction.navigationType == .linkActivated,
                  let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            if url.scheme == "about" { decisionHandler(.allow); return }
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        }
    }
}
