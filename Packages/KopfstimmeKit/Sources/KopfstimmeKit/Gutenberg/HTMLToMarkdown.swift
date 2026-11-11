import Foundation

/// Block-HTML → Markdown (best effort). Gegenstück zu `Gutenberg.blocks(fromMarkdown:)`.
enum HTMLToMarkdown {
    static func convert(_ html: String) -> String {
        var source = RegexText.normalizeNewlines(html)
        source = RegexText.replace("<!--[\\s\\S]*?-->", in: source, with: "")

        var placeholders: [String] = []
        func placeholder(_ markdown: String) -> String {
            placeholders.append(markdown)
            return "<ks-block data-i=\"\(placeholders.count - 1)\"></ks-block>"
        }

        // Zitate (rekursiv)
        source = RegexText.replaceMatches("<blockquote[^>]*>([\\s\\S]*?)</blockquote>", in: source) { groups in
            let inner = convert(groups[1])
            let quoted = inner.components(separatedBy: "\n")
                .map { $0.isEmpty ? ">" : "> " + $0 }
                .joined(separator: "\n")
            return placeholder(quoted)
        }

        // Code-Blöcke
        source = RegexText.replaceMatches("<pre[^>]*>\\s*(?:<code[^>]*>)?([\\s\\S]*?)(?:</code>)?\\s*</pre>", in: source) { groups in
            let code = HTMLText.decodeEntities(groups[1])
            return placeholder("```\n" + code + "\n```")
        }

        // Bilder in <figure>
        source = RegexText.replaceMatches("<figure[^>]*>([\\s\\S]*?)</figure>", in: source) { groups in
            let inner = groups[1]
            guard let imgTag = RegexText.firstGroup("(<img[^>]*>)", in: inner) else {
                return inner   // z. B. Embeds: Inhalt behalten
            }
            let src = attribute("src", in: imgTag) ?? ""
            let alt = attribute("alt", in: imgTag) ?? ""
            var markdown = "![\(alt)](\(src)"
            if let captionHTML = RegexText.firstGroup("<figcaption[^>]*>([\\s\\S]*?)</figcaption>", in: inner) {
                let caption = Gutenberg.plainText(fromHTML: captionHTML)
                    .replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "\"", with: "'")
                if !caption.isEmpty { markdown += " \"\(caption)\"" }
            }
            markdown += ")"
            return placeholder(markdown)
        }

        let markdown = walk(source, placeholders: placeholders)
        return tidy(markdown)
    }

    // MARK: - Tag-Walker

    private struct ListContext {
        let ordered: Bool
        var counter: Int
    }

    private static func walk(_ html: String, placeholders: [String]) -> String {
        var out = ""
        var pendingBreak = 0
        var trimNext = true
        var lists: [ListContext] = []
        var links: [String] = []

        func block(_ newlines: Int) {
            pendingBreak = max(pendingBreak, newlines)
            trimNext = true
        }

        func write(_ text: String) {
            guard !text.isEmpty else { return }
            if pendingBreak > 0, !out.isEmpty {
                while out.hasSuffix(" ") { out.removeLast() }
                out += String(repeating: "\n", count: pendingBreak)
            }
            pendingBreak = 0
            out += text
        }

        func appendText(_ raw: String) {
            let decoded = HTMLText.decodeEntities(raw)
            var collapsed = ""
            var lastWasSpace = false
            for character in decoded {
                if character.isWhitespace {
                    if !lastWasSpace { collapsed.append(" ") }
                    lastWasSpace = true
                } else {
                    collapsed.append(character)
                    lastWasSpace = false
                }
            }
            if trimNext {
                collapsed = String(collapsed.drop(while: { $0 == " " }))
            }
            guard !collapsed.isEmpty else { return }
            write(collapsed)
            trimNext = false
        }

        func handleTag(_ rawTag: String) {
            var tag = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
            let closing = tag.hasPrefix("/")
            if closing { tag.removeFirst() }
            let name = String(tag.prefix(while: { $0.isLetter || $0.isNumber || $0 == "-" })).lowercased()

            switch name {
            case "p", "div", "section", "header", "footer", "figcaption":
                block(2)
            case "h1", "h2", "h3", "h4", "h5", "h6":
                block(2)
                if !closing, let level = Int(name.dropFirst()) {
                    write(String(repeating: "#", count: level) + " ")
                    trimNext = true
                }
            case "ul", "ol":
                if closing {
                    if !lists.isEmpty { lists.removeLast() }
                    block(lists.isEmpty ? 2 : 1)
                } else {
                    block(lists.isEmpty ? 2 : 1)
                    lists.append(ListContext(ordered: name == "ol", counter: 0))
                }
            case "li":
                if closing { break }
                block(1)
                let depth = max(lists.count - 1, 0)
                let indent = String(repeating: "  ", count: depth)
                var marker = "- "
                if !lists.isEmpty, lists[lists.count - 1].ordered {
                    lists[lists.count - 1].counter += 1
                    marker = "\(lists[lists.count - 1].counter). "
                    if depth > 0 { marker = " " + marker }
                }
                write(indent + marker)
                trimNext = true
            case "br":
                block(1)
            case "hr":
                block(2)
                write("---")
                block(2)
            case "strong", "b":
                write("**")
                trimNext = false
            case "em", "i":
                write("*")
                trimNext = false
            case "code":
                write("`")
                trimNext = false
            case "a":
                if closing {
                    let href = links.popLast() ?? ""
                    write(href.isEmpty ? "" : "](\(href))")
                } else {
                    let href = attribute("href", in: "<" + tag + ">") ?? ""
                    links.append(href)
                    if !href.isEmpty { write("[") }
                    trimNext = false
                }
            case "img":
                let src = attribute("src", in: "<" + tag + ">") ?? ""
                let alt = attribute("alt", in: "<" + tag + ">") ?? ""
                if !src.isEmpty { write("![\(alt)](\(src))") }
            case "ks-block":
                if !closing, let indexText = attribute("data-i", in: "<" + tag + ">"),
                   let placeholderIndex = Int(indexText), placeholders.indices.contains(placeholderIndex) {
                    block(2)
                    write(placeholders[placeholderIndex])
                    block(2)
                }
            default:
                break
            }
        }

        var index = html.startIndex
        while index < html.endIndex {
            guard let open = html[index...].firstIndex(of: "<") else {
                appendText(String(html[index...]))
                break
            }
            if open > index { appendText(String(html[index..<open])) }
            guard let close = html[open...].firstIndex(of: ">") else {
                appendText(String(html[open...]))
                break
            }
            handleTag(String(html[html.index(after: open)..<close]))
            index = html.index(after: close)
        }

        return out
    }

    // MARK: - Helfer

    static func attribute(_ name: String, in tag: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        if let value = RegexText.firstGroup("\\s\(escaped)\\s*=\\s*\"([^\"]*)\"", in: tag)
            ?? RegexText.firstGroup("\\s\(escaped)\\s*=\\s*'([^']*)'", in: tag) {
            return HTMLText.decodeEntities(value)
        }
        return nil
    }

    static func tidy(_ markdown: String) -> String {
        let lines = markdown.components(separatedBy: "\n").map { line -> String in
            var trimmed = line
            while trimmed.hasSuffix(" ") { trimmed.removeLast() }
            return trimmed
        }
        var result: [String] = []
        var blankRun = 0
        for line in lines {
            if line.isEmpty {
                blankRun += 1
                if blankRun > 1 { continue }
            } else {
                blankRun = 0
            }
            result.append(line)
        }
        return result.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
