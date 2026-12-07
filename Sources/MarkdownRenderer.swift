import Foundation
import UniformTypeIdentifiers

/// A small, deliberately dependency-free Markdown-to-HTML renderer for the
/// optional preview. Raw HTML is always escaped. It supports the CommonMark/GFM
/// subset people use most in notes and READMEs: headings, paragraphs, emphasis,
/// links, images, lists, task lists, blockquotes, fenced code and simple tables.
enum MarkdownRenderer {
    static func render(_ source: String, fontSize: Double) -> String {
        let body = renderBlocks(source.replacingOccurrences(of: "\r\n", with: "\n")
                                      .replacingOccurrences(of: "\r", with: "\n"))
        return """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="color-scheme" content="light dark">
        <style>
        :root { color-scheme: light dark; }
        * { box-sizing: border-box; }
        html, body { margin: 0; padding: 0; }
        body {
          background: #ffffff;
          color: #1d1d1f;
          font: \(max(12, min(24, fontSize)))px/1.68 -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif;
        }
        .markdown-body { max-width: 860px; margin: 0 auto; padding: 30px 40px 100px; }
        h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin: 1.4em 0 0.55em; font-weight: 650; }
        h1 { font-size: 1.9em; border-bottom: 1px solid #e5e5e7; padding-bottom: 0.25em; }
        h2 { font-size: 1.48em; border-bottom: 1px solid #ececef; padding-bottom: 0.2em; }
        h3 { font-size: 1.24em; }
        h4 { font-size: 1.08em; }
        p { margin: 0.65em 0; }
        a { color: #0a84ff; text-decoration: none; }
        a:hover { text-decoration: underline; }
        strong { font-weight: 650; }
        code {
          font: 0.9em "SF Mono", Menlo, monospace;
          background: #f2f2f5;
          border-radius: 4px;
          padding: 0.12em 0.34em;
        }
        pre {
          background: #f6f6f8;
          border: 1px solid #e8e8ec;
          border-radius: 8px;
          padding: 14px 16px;
          overflow-x: auto;
          line-height: 1.48;
        }
        pre code { background: transparent; padding: 0; font-size: 0.88em; }
        blockquote {
          margin: 1em 0;
          padding: 0.1em 0 0.1em 1em;
          border-left: 3px solid #c7c7cc;
          color: #636366;
        }
        ul, ol { padding-left: 1.65em; margin: 0.55em 0; }
        li { margin: 0.22em 0; }
        li.task { list-style: none; margin-left: -1.25em; }
        li.task input { margin-right: 0.45em; }
        hr { border: 0; border-top: 1px solid #dedee3; margin: 1.6em 0; }
        img { max-width: 100%; height: auto; border-radius: 7px; }
        table { border-collapse: collapse; margin: 1em 0; display: block; overflow-x: auto; }
        th, td { border: 1px solid #dedee3; padding: 7px 10px; text-align: left; }
        th { background: #f7f7f9; font-weight: 600; }
        .empty { color: #8e8e93; font-style: italic; }
        @media (prefers-color-scheme: dark) {
          body { background: #1e1e1e; color: #e5e5e7; }
          h1 { border-color: #3a3a3c; }
          h2 { border-color: #343436; }
          code { background: #2c2c2e; }
          pre { background: #252527; border-color: #3a3a3c; }
          blockquote { border-color: #5a5a5e; color: #a1a1a6; }
          hr { border-color: #3a3a3c; }
          th, td { border-color: #3a3a3c; }
          th { background: #2a2a2c; }
          .empty { color: #8e8e93; }
        }
        </style>
        </head>
        <body><article class="markdown-body">\(body)</article></body>
        </html>
        """
    }

    /// WKWebView cannot reliably read relative file images from loadHTMLString.
    /// Inline the local images as data URLs so relative Markdown images work
    /// without granting the web view broad filesystem access.
    static func embeddingLocalImages(_ html: String, baseURL: URL?) -> String {
        guard let baseURL else { return html }
        guard let regex = try? NSRegularExpression(pattern: #"(<img\b[^>]*\bsrc=\")([^\"]+)(\")"#) else {
            return html
        }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var result = html
        let basePath = baseURL.standardizedFileURL.path
        for match in matches.reversed() {
            guard match.numberOfRanges >= 3 else { continue }
            let srcRange = match.range(at: 2)
            guard srcRange.location != NSNotFound else { continue }
            let src = ns.substring(with: srcRange)
            let lower = src.lowercased()
            if lower.hasPrefix("http://") || lower.hasPrefix("https://")
                || lower.hasPrefix("data:") || lower.hasPrefix("file:")
                || src.hasPrefix("#") { continue }
            guard let decoded = src.removingPercentEncoding else { continue }
            let candidate = baseURL.appendingPathComponent(decoded).standardizedFileURL
            guard candidate.path == basePath || candidate.path.hasPrefix(basePath + "/") else { continue }
            guard let data = try? Data(contentsOf: candidate), data.count <= 25_000_000 else { continue }
            let mime = UTType(filenameExtension: candidate.pathExtension)?.preferredMIMEType
                ?? "application/octet-stream"
            let dataURL = "data:\(mime);base64,\(data.base64EncodedString())"
            result = (result as NSString).replacingCharacters(in: srcRange, with: dataURL)
        }
        return result
    }

    // MARK: - Block parser

    private static func renderBlocks(_ source: String) -> String {
        let lines = source.components(separatedBy: "\n")
        var out: [String] = []
        var paragraph: [String] = []
        var index = 0

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            out.append("<p>\(renderInline(paragraph.joined(separator: " ")))</p>")
            paragraph.removeAll()
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                flushParagraph()
                index += 1
                continue
            }

            if let fence = fenceInfo(trimmed) {
                flushParagraph()
                var code: [String] = []
                index += 1
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[index])
                    index += 1
                }
                if index < lines.count { index += 1 }
                let language = fence.isEmpty ? "" : " class=\"language-\(escapeAttribute(fence))\""
                out.append("<pre><code\(language)>\(escape(code.joined(separator: "\n")))</code></pre>")
                continue
            }

            if let heading = headingInfo(trimmed) {
                flushParagraph()
                let level = min(6, max(1, heading.level))
                out.append("<h\(level)>\(renderInline(heading.text))</h\(level)>")
                index += 1
                continue
            }

            if isHorizontalRule(trimmed) {
                flushParagraph()
                out.append("<hr>")
                index += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                flushParagraph()
                var quote: [String] = []
                while index < lines.count {
                    let q = lines[index].trimmingCharacters(in: .whitespaces)
                    guard q.hasPrefix(">") else { break }
                    var content = String(q.dropFirst())
                    if content.hasPrefix(" ") { content.removeFirst() }
                    quote.append(content)
                    index += 1
                }
                out.append("<blockquote>\(renderBlocks(quote.joined(separator: "\n")))</blockquote>")
                continue
            }

            if isTableStart(lines: lines, at: index) {
                flushParagraph()
                let rendered = renderTable(lines: lines, start: index)
                out.append(rendered.html)
                index = rendered.next
                continue
            }

            if isListLine(trimmed) {
                flushParagraph()
                let rendered = renderList(lines: lines, start: index)
                out.append(rendered.html)
                index = rendered.next
                continue
            }

            paragraph.append(trimmed)
            index += 1
        }
        flushParagraph()
        return out.joined(separator: "\n")
    }

    private static func fenceInfo(_ trimmed: String) -> String? {
        var t = trimmed
        guard t.hasPrefix("```") else { return nil }
        t.removeFirst(3)
        return t.trimmingCharacters(in: .whitespaces)
    }

    private static func headingInfo(_ trimmed: String) -> (level: Int, text: String)? {
        var count = 0
        for ch in trimmed {
            if ch == "#" { count += 1 } else { break }
        }
        guard count > 0, count <= 6,
              trimmed.dropFirst(count).first == " " else { return nil }
        let text = String(trimmed.dropFirst(count)).trimmingCharacters(in: .whitespaces)
        return (count, text)
    }

    private static func isHorizontalRule(_ trimmed: String) -> Bool {
        let chars = trimmed.filter { $0 != " " }
        guard chars.count >= 3, let first = chars.first,
              first == "-" || first == "*" || first == "_" else { return false }
        return chars.allSatisfy { $0 == first }
    }

    private static func isListLine(_ trimmed: String) -> Bool {
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
            return true
        }
        var digits = 0
        for ch in trimmed {
            if ch.isNumber { digits += 1 } else { break }
        }
        guard digits > 0, trimmed.dropFirst(digits).hasPrefix(". ") else { return false }
        return true
    }

    private static func listInfo(_ trimmed: String) -> (ordered: Bool, start: Int, text: String, task: Bool?) {
        if let range = trimmed.range(of: ". ") {
            let number = Int(trimmed[..<range.lowerBound]) ?? 1
            return (true, number, String(trimmed[range.upperBound...]), nil)
        }
        var text = String(trimmed.dropFirst(2))
        var task: Bool? = nil
        if text.hasPrefix("[ ] ") { task = false; text = String(text.dropFirst(4)) }
        else if text.lowercased().hasPrefix("[x] ") { task = true; text = String(text.dropFirst(4)) }
        return (false, 1, text, task)
    }

    private static func renderList(lines: [String], start: Int) -> (html: String, next: Int) {
        let first = lines[start].trimmingCharacters(in: .whitespaces)
        let firstInfo = listInfo(first)
        let ordered = firstInfo.ordered
        var items: [String] = []
        var index = start
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard isListLine(trimmed) else { break }
            let info = listInfo(trimmed)
            // A simple list ends when the list kind changes.
            guard info.ordered == ordered else { break }
            var content = renderInline(info.text)
            if let task = info.task {
                let checked = task ? " checked" : ""
                content = "<input type=\"checkbox\" disabled\(checked)> " + content
                items.append("<li class=\"task\">\(content)</li>")
            } else {
                items.append("<li>\(content)</li>")
            }
            index += 1
        }
        let tag = ordered ? "ol" : "ul"
        let startAttr = ordered && firstInfo.start != 1 ? " start=\"\(firstInfo.start)\"" : ""
        return ("<\(tag)\(startAttr)>\(items.joined())</\(tag)>", index)
    }

    private static func isTableStart(lines: [String], at index: Int) -> Bool {
        guard index + 1 < lines.count else { return false }
        let header = lines[index].trimmingCharacters(in: .whitespaces)
        let separator = lines[index + 1].trimmingCharacters(in: .whitespaces)
        guard header.contains("|"), separator.contains("|") else { return false }
        let cells = splitTableCells(separator)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            let c = cell.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ":", with: "")
            return c.count >= 3 && c.allSatisfy { $0 == "-" }
        }
    }

    private static func splitTableCells(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        return t.split(separator: "|", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
    }

    private static func renderTable(lines: [String], start: Int) -> (html: String, next: Int) {
        let headers = splitTableCells(lines[start])
        var index = start + 2
        var rows: [[String]] = []
        while index < lines.count {
            let line = lines[index]
            guard line.contains("|"), !line.trimmingCharacters(in: .whitespaces).isEmpty else { break }
            rows.append(splitTableCells(line))
            index += 1
        }
        var html = "<table><thead><tr>"
        for header in headers { html += "<th>\(renderInline(header))</th>" }
        html += "</tr></thead><tbody>"
        for row in rows {
            html += "<tr>"
            for col in 0..<headers.count {
                let value = col < row.count ? row[col] : ""
                html += "<td>\(renderInline(value))</td>"
            }
            html += "</tr>"
        }
        html += "</tbody></table>"
        return (html, index)
    }

    // MARK: - Inline parser

    private static func renderInline(_ text: String) -> String {
        var codeSpans: [String] = []
        var mathSpans: [String] = []
        var protected = ""
        let chars = Array(text)
        var i = 0
        func mathToken(_ html: String) -> String {
            let token = "\u{E002}\(mathSpans.count)\u{E003}"
            mathSpans.append(html)
            return token
        }
        while i < chars.count {
            // Protect LaTeX math from Markdown emphasis/link processing. The
            // delimiters are restored afterwards for KaTeX's auto-render.
            if chars[i] == "\\", i + 1 < chars.count,
               chars[i + 1] == "[" || chars[i + 1] == "(" {
                let closeChar: Character = chars[i + 1] == "[" ? "]" : ")"
                var j = i + 2
                var found = -1
                while j + 1 < chars.count {
                    if chars[j] == "\\", chars[j + 1] == closeChar {
                        found = j
                        break
                    }
                    j += 1
                }
                if found >= 0 {
                    let content = String(chars[(i + 2)..<found])
                    let open = chars[i + 1] == "[" ? "\\[" : "\\("
                    let close = chars[i + 1] == "[" ? "\\]" : "\\)"
                    protected += mathToken(open + escape(content) + close)
                    i = found + 2
                    continue
                }
            }
            if chars[i] == "$" {
                if i + 1 < chars.count, chars[i + 1] == "$" {
                    var j = i + 2
                    var found = -1
                    while j + 1 < chars.count {
                        if chars[j] == "$", chars[j + 1] == "$" {
                            found = j
                            break
                        }
                        j += 1
                    }
                    if found >= 0 {
                        let content = String(chars[(i + 2)..<found])
                        protected += mathToken("$$" + escape(content) + "$$")
                        i = found + 2
                        continue
                    }
                } else if i + 2 < chars.count,
                          !chars[i + 1].isWhitespace,
                          let close = findInlineDollar(chars, from: i + 1) {
                    let content = String(chars[(i + 1)..<close])
                    if !content.isEmpty, !content.hasSuffix("\n") {
                        protected += mathToken("$" + escape(content) + "$")
                        i = close + 1
                        continue
                    }
                }
            }
            if chars[i] == "`" {
                var count = 1
                while i + count < chars.count, chars[i + count] == "`" { count += 1 }
                let lookFrom = i + count
                var j = lookFrom
                var found = false
                while j < chars.count {
                    if chars[j] == "`" {
                        var closeCount = 1
                        while j + closeCount < chars.count, chars[j + closeCount] == "`" { closeCount += 1 }
                        if closeCount == count {
                            let content = String(chars[lookFrom..<j])
                            let token = "\u{E000}\(codeSpans.count)\u{E001}"
                            codeSpans.append("<code>\(escape(content))</code>")
                            protected += token
                            i = j + count
                            found = true
                            break
                        }
                        j += closeCount
                    } else {
                        j += 1
                    }
                }
                if !found {
                    protected += String(chars[i])
                    i += 1
                }
            } else {
                protected += String(chars[i])
                i += 1
            }
        }

        var result = escape(protected)
        // Images before links.
        result = replace(pattern: #"!\[([^\]]*)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)"#,
                         in: result) { groups in
            let alt = groups.count > 1 ? groups[1] : ""
            let src = groups.count > 2 ? groups[2] : ""
            let title = groups.count > 3 && !groups[3].isEmpty ? " title=\"\(groups[3])\"" : ""
            return "<img src=\"\(safeURL(src))\" alt=\"\(alt)\"\(title)>"
        }
        result = replace(pattern: #"\[([^\]]+)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)"#,
                         in: result) { groups in
            let label = groups.count > 1 ? groups[1] : ""
            let href = groups.count > 2 ? groups[2] : ""
            let title = groups.count > 3 && !groups[3].isEmpty ? " title=\"\(groups[3])\"" : ""
            return "<a href=\"\(safeURL(href))\"\(title)>\(label)</a>"
        }
        result = replace(pattern: #"\*\*(.+?)\*\*"#, in: result) { "<strong>\($0[1])</strong>" }
        result = replace(pattern: #"__(.+?)__"#, in: result) { "<strong>\($0[1])</strong>" }
        result = replace(pattern: #"~~(.+?)~~"#, in: result) { "<del>\($0[1])</del>" }
        result = replace(pattern: #"(?<!\*)\*([^*\n]+?)\*(?!\*)"#, in: result) { "<em>\($0[1])</em>" }
        result = replace(pattern: #"(?<!_)_([^_\n]+?)_(?!_)"#, in: result) { "<em>\($0[1])</em>" }
        for (idx, code) in codeSpans.enumerated() {
            result = result.replacingOccurrences(of: "\u{E000}\(idx)\u{E001}", with: code)
        }
        for (idx, math) in mathSpans.enumerated() {
            result = result.replacingOccurrences(of: "\u{E002}\(idx)\u{E003}", with: math)
        }
        return result
    }

    private static func findInlineDollar(_ chars: [Character], from start: Int) -> Int? {
        var i = start
        while i < chars.count {
            if chars[i] == "\\" {
                i += 2
                continue
            }
            if chars[i] == "$" {
                if i > start, !chars[i - 1].isWhitespace { return i }
                return nil
            }
            i += 1
        }
        return nil
    }

    private static func replace(pattern: String, in text: String,
                              _ transform: ([String]) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var result = text
        for match in matches.reversed() {
            var groups: [String] = []
            for index in 0..<match.numberOfRanges {
                let range = match.range(at: index)
                groups.append(range.location == NSNotFound ? "" : ns.substring(with: range))
            }
            result = (result as NSString).replacingCharacters(in: match.range, with: transform(groups))
        }
        return result
    }

    private static func safeURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower.hasPrefix("javascript:") || lower.hasPrefix("data:") { return "#" }
        return escapeAttribute(trimmed.replacingOccurrences(of: " ", with: "%20"))
    }

    private static func escape(_ string: String) -> String {
        string.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func escapeAttribute(_ string: String) -> String {
        escape(string).replacingOccurrences(of: "\"", with: "&quot;")
    }
}
