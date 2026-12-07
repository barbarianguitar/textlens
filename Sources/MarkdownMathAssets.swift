import Foundation

/// KaTeX is vendored into the app bundle so math preview works offline.
/// No remote scripts are loaded and Markdown raw HTML remains escaped.
enum MarkdownMathAssets {
    static let shared = Assets()

    struct Assets {
        let baseURL: URL?
        let css: String
        let katexJS: String
        let autoRenderJS: String

        init() {
            let root = Bundle.main.resourceURL?.appendingPathComponent("katex")
            func read(_ name: String) -> String? {
                guard let root else { return nil }
                return try? String(contentsOf: root.appendingPathComponent(name),
                                   encoding: .utf8)
            }
            let css = read("katex.min.css")
            let katexJS = read("katex.min.js")
            let autoJS = read("auto-render.min.js")
            if let root, css != nil, katexJS != nil, autoJS != nil {
                self.baseURL = root
                self.css = css ?? ""
                self.katexJS = katexJS ?? ""
                self.autoRenderJS = autoJS ?? ""
            } else {
                self.baseURL = nil
                self.css = ""
                self.katexJS = ""
                self.autoRenderJS = ""
            }
        }

        var isAvailable: Bool { baseURL != nil }
    }

    static func inject(into html: String) -> String {
        guard shared.isAvailable else { return html }
        let css = shared.css.replacingOccurrences(of: "</style", with: "<\\/style")
        let katex = shared.katexJS.replacingOccurrences(of: "</script", with: "<\\/script")
        let auto = shared.autoRenderJS.replacingOccurrences(of: "</script", with: "<\\/script")
        let style = """
        <style>\(css)
        .katex-display { overflow-x: auto; overflow-y: hidden; padding: 0.35em 0; }
        .katex { font-size: 1.06em; }
        </style>
        """
        let script = """
        <script>\(katex)</script>
        <script>\(auto)</script>
        <script>
        (function () {
          try {
            renderMathInElement(document.querySelector('.markdown-body'), {
              delimiters: [
                {left: '$$', right: '$$', display: true},
                {left: '\\\\[', right: '\\\\]', display: true},
                {left: '\\\\(', right: '\\\\)', display: false},
                {left: '$', right: '$', display: false}
              ],
              throwOnError: false,
              ignoredTags: ['script', 'noscript', 'style', 'textarea', 'pre', 'code']
            });
          } catch (e) {}
        })();
        </script>
        """
        var result = html
        if let range = result.range(of: "</head>") {
            result.replaceSubrange(range, with: style + "</head>")
        }
        if let range = result.range(of: "</body>") {
            result.replaceSubrange(range, with: script + "</body>")
        }
        return result
    }
}
