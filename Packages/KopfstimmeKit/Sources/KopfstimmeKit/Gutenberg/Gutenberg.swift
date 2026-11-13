import Foundation

public enum Gutenberg {
    /// Präfix für lokale Bild-Referenzen im Markdown: ![Alt](kopfstimme-image://<attachmentID> "Bildunterschrift")
    public static let imageScheme = "kopfstimme-image://"

    /// Markdown (Überschriften ##/###, Absätze, - / 1. Listen, > Zitate, ``` Code, ---, **fett**, *kursiv*, [Link](url),
    /// Bilder als ![Alt](kopfstimme-image://<attachmentID>)) → Gutenberg-Block-HTML.
    /// `media` ordnet attachmentID → hochgeladenes WPMedia zu (wp:image {"id":…} + Klasse wp-image-<id>).
    /// Unbekannte Bild-IDs werden weggelassen. Ausgabe muss vom Block-Editor ohne "ungültiger Block" geöffnet werden.
    public static func blocks(fromMarkdown markdown: String, media: [String: WPMedia] = [:]) -> String {
        let lines = RegexText.normalizeNewlines(markdown).components(separatedBy: "\n")
        let parsed = MarkdownParser.parseBlocks(lines)
        return BlockSerializer.serialize(parsed, media: media)
    }

    /// Block-HTML → Markdown (für Import/Bearbeitung bestehender Posts, best effort)
    public static func markdown(fromBlocks html: String) -> String {
        HTMLToMarkdown.convert(html)
    }

    /// Block-HTML/HTML → Klartext
    public static func plainText(fromHTML html: String) -> String {
        var text = RegexText.normalizeNewlines(html)
        text = RegexText.replace("<!--[\\s\\S]*?-->", in: text, with: "")
        text = RegexText.replace("<(script|style)[^>]*>[\\s\\S]*?</\\1>", in: text, with: "")
        text = RegexText.replace("<br\\s*/?>", in: text, with: "\n")
        text = RegexText.replace("</(li|figcaption|tr|dt|dd)\\s*>", in: text, with: "\n")
        text = RegexText.replace("</(p|h[1-6]|blockquote|pre|figure|ul|ol|div|table|section|header|footer)\\s*>|<hr[^>]*>",
                                 in: text, with: "\n\n")
        text = RegexText.replace("<[^>]+>", in: text, with: "")
        text = HTMLText.decodeEntities(text)

        var paragraphs: [String] = []
        var current: [String] = []
        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            if line.isEmpty {
                if !current.isEmpty {
                    paragraphs.append(current.joined(separator: "\n"))
                    current = []
                }
            } else {
                current.append(line)
            }
        }
        if !current.isEmpty { paragraphs.append(current.joined(separator: "\n")) }
        return paragraphs.joined(separator: "\n\n")
    }

    /// Inline-Markdown (**fett**, *kursiv*, `code`, [Link](url)) → escaped HTML.
    public static func inlineHTML(fromMarkdown text: String) -> String {
        InlineRenderer.render(Array(text))
    }
}

// MARK: - Markdown-Modell

indirect enum MarkdownBlock: Equatable {
    case paragraph(String)
    case heading(level: Int, text: String)
    case list(ordered: Bool, items: [MarkdownListItem])
    case quote([MarkdownBlock])
    case code(String)
    case separator
    case image(alt: String, url: String, caption: String?)
    /// Link allein in einer Zeile zu einem Dienst, den WordPress einbettet (YouTube, Vimeo, Spotify …).
    case embed(url: String, type: String, provider: String)
}

struct MarkdownListItem: Equatable {
    var text: String
    var children: [MarkdownBlock]
}

// MARK: - Markdown-Parser (Blockebene)

enum MarkdownParser {
    struct ListMarker {
        let indent: Int
        let ordered: Bool
        let content: String
    }

    static func parseBlocks(_ lines: [String]) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var index = 0

        func flushParagraph() {
            let text = paragraph.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { blocks.append(.paragraph(text)) }
            paragraph = []
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                flushParagraph()
                index += 1
                continue
            }

            // Code-Zaun
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushParagraph()
                let fence = String(trimmed.prefix(3))
                var code: [String] = []
                index += 1
                while index < lines.count,
                      !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                    code.append(lines[index])
                    index += 1
                }
                index += 1   // schließenden Zaun überspringen
                blocks.append(.code(code.joined(separator: "\n")))
                continue
            }

            if let headingBlock = heading(trimmed) {
                flushParagraph()
                blocks.append(headingBlock)
                index += 1
                continue
            }

            if isSeparator(trimmed) {
                flushParagraph()
                blocks.append(.separator)
                index += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                flushParagraph()
                var inner: [String] = []
                while index < lines.count {
                    let quoteLine = lines[index].trimmingCharacters(in: .whitespaces)
                    guard quoteLine.hasPrefix(">") else { break }
                    var rest = quoteLine.dropFirst()
                    if rest.first == " " { rest = rest.dropFirst() }
                    inner.append(String(rest))
                    index += 1
                }
                blocks.append(.quote(parseBlocks(inner)))
                continue
            }

            if let image = imageLine(trimmed) {
                flushParagraph()
                blocks.append(image)
                index += 1
                continue
            }

            // Ein bekannter Link allein in seiner Zeile (davor und danach Leerzeile) → Einbettung wie in WordPress.
            if paragraph.isEmpty,
               index + 1 >= lines.count || lines[index + 1].trimmingCharacters(in: .whitespaces).isEmpty,
               let embed = embedLine(trimmed) {
                blocks.append(embed)
                index += 1
                continue
            }

            if listMarker(line) != nil {
                flushParagraph()
                let (list, next) = parseList(lines, from: index)
                blocks.append(list)
                index = max(next, index + 1)
                continue
            }

            paragraph.append(trimmed)
            index += 1
        }
        flushParagraph()
        return blocks
    }

    static func heading(_ trimmed: String) -> MarkdownBlock? {
        let hashes = trimmed.prefix(while: { $0 == "#" }).count
        guard hashes >= 1, hashes <= 6 else { return nil }
        let rest = trimmed.dropFirst(hashes)
        guard rest.first == " " else { return nil }
        var text = rest.trimmingCharacters(in: .whitespaces)
        // optionale schließende #
        while text.hasSuffix("#") { text.removeLast() }
        text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        // H1 ist der Post-Titel → im Inhalt als H2
        return .heading(level: max(hashes, 2), text: text)
    }

    static func isSeparator(_ trimmed: String) -> Bool {
        let compact = trimmed.filter { $0 != " " }
        guard compact.count >= 3, let first = compact.first, first == "-" || first == "*" || first == "_" else {
            return false
        }
        return compact.allSatisfy { $0 == first }
    }

    static func imageLine(_ trimmed: String) -> MarkdownBlock? {
        guard trimmed.hasPrefix("!["), trimmed.hasSuffix(")"),
              let middle = trimmed.range(of: "](") else { return nil }
        let alt = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: 2)..<middle.lowerBound])
        var inside = String(trimmed[middle.upperBound..<trimmed.index(before: trimmed.endIndex)])
            .trimmingCharacters(in: .whitespaces)
        guard !inside.isEmpty else { return nil }
        var caption: String?
        if let space = inside.firstIndex(of: " ") {
            let titlePart = inside[inside.index(after: space)...].trimmingCharacters(in: .whitespaces)
            if titlePart.count >= 2, titlePart.hasPrefix("\""), titlePart.hasSuffix("\"") {
                caption = String(titlePart.dropFirst().dropLast())
            }
            inside = String(inside[..<space])
        }
        if inside.hasPrefix("<"), inside.hasSuffix(">") {
            inside = String(inside.dropFirst().dropLast())
        }
        return .image(alt: alt, url: inside, caption: caption)
    }

    /// Anbieter, die WordPress von Haus aus per oEmbed einbettet: Host-Endung → (Typ, Anbieter-Slug).
    static let embedProviders: [(host: String, type: String, provider: String)] = [
        ("youtube.com", "video", "youtube"), ("youtu.be", "video", "youtube"),
        ("vimeo.com", "video", "vimeo"), ("tiktok.com", "video", "tiktok"),
        ("ted.com", "video", "ted"), ("dailymotion.com", "video", "dailymotion"),
        ("wordpress.tv", "video", "wordpress-tv"), ("videopress.com", "video", "videopress"),
        ("open.spotify.com", "rich", "spotify"), ("soundcloud.com", "rich", "soundcloud"),
        ("mixcloud.com", "rich", "mixcloud"), ("flickr.com", "photo", "flickr"),
        ("flic.kr", "photo", "flickr"), ("pinterest.com", "rich", "pinterest"),
        ("reddit.com", "rich", "reddit"), ("tumblr.com", "rich", "tumblr"),
        ("pocketcasts.com", "rich", "pocket-casts"), ("issuu.com", "rich", "issuu"),
        ("slideshare.net", "rich", "slideshare"), ("speakerdeck.com", "rich", "speaker-deck"),
        ("bsky.app", "rich", "bluesky"),
    ]

    /// `https://www.youtube.com/watch?v=…` bzw. `<https://…>` allein in der Zeile → `.embed`.
    static func embedLine(_ trimmed: String) -> MarkdownBlock? {
        var text = trimmed
        if text.hasPrefix("<"), text.hasSuffix(">") { text = String(text.dropFirst().dropLast()) }
        guard !text.contains(where: { $0.isWhitespace }),
              let url = URL(string: text), url.scheme?.lowercased() == "https",
              var host = url.host()?.lowercased() else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        guard let match = embedProviders.first(where: { host == $0.host || host.hasSuffix("." + $0.host) }) else {
            return nil
        }
        return .embed(url: text, type: match.type, provider: match.provider)
    }

    static func listMarker(_ line: String) -> ListMarker? {
        var indent = 0
        for character in line {
            if character == " " { indent += 1 } else if character == "\t" { indent += 4 } else { break }
        }
        let rest = line.drop(while: { $0 == " " || $0 == "\t" })
        guard let first = rest.first else { return nil }
        if first == "-" || first == "*" || first == "+" {
            let after = rest.dropFirst()
            guard after.first == " " else { return nil }
            return ListMarker(indent: indent, ordered: false,
                              content: after.trimmingCharacters(in: .whitespaces))
        }
        let digits = rest.prefix(while: { $0.isASCII && $0.isNumber })
        guard !digits.isEmpty, digits.count <= 9 else { return nil }
        let after = rest.dropFirst(digits.count)
        guard let punctuation = after.first, punctuation == "." || punctuation == ")" else { return nil }
        let content = after.dropFirst()
        guard content.first == " " else { return nil }
        return ListMarker(indent: indent, ordered: true, content: content.trimmingCharacters(in: .whitespaces))
    }

    /// Parst eine Liste ab `start` (muss eine Listenzeile sein). Liefert Block und nächsten Index.
    static func parseList(_ lines: [String], from start: Int) -> (MarkdownBlock, Int) {
        guard let first = listMarker(lines[start]) else {
            return (.paragraph(lines[start].trimmingCharacters(in: .whitespaces)), start + 1)
        }
        let baseIndent = first.indent
        let ordered = first.ordered
        var items: [MarkdownListItem] = []
        var index = start

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                // Liste läuft nur weiter, wenn danach wieder ein passender Listenpunkt kommt.
                var lookahead = index + 1
                while lookahead < lines.count,
                      lines[lookahead].trimmingCharacters(in: .whitespaces).isEmpty {
                    lookahead += 1
                }
                if lookahead < lines.count, let marker = listMarker(lines[lookahead]),
                   marker.indent >= baseIndent + 2 || marker.ordered == ordered {
                    index = lookahead
                    continue
                }
                break
            }

            if let marker = listMarker(line) {
                if marker.indent >= baseIndent + 2 {
                    if items.isEmpty { items.append(MarkdownListItem(text: "", children: [])) }
                    let (nested, next) = parseList(lines, from: index)
                    items[items.count - 1].children.append(nested)
                    index = max(next, index + 1)
                    continue
                }
                if marker.indent < baseIndent || marker.ordered != ordered { break }
                items.append(MarkdownListItem(text: marker.content, children: []))
                index += 1
                continue
            }

            // Fortsetzungszeile (lazy continuation)
            if isSeparator(trimmed) || trimmed.hasPrefix(">") || trimmed.hasPrefix("```")
                || trimmed.hasPrefix("~~~") || heading(trimmed) != nil || imageLine(trimmed) != nil
                || items.isEmpty {
                break
            }
            items[items.count - 1].text += " " + trimmed
            index += 1
        }
        return (.list(ordered: ordered, items: items), index)
    }
}

// MARK: - Serialisierung (Core-Block-save()-Markup)

enum BlockSerializer {
    static func serialize(_ blocks: [MarkdownBlock], media: [String: WPMedia]) -> String {
        blocks.compactMap { serialize($0, media: media) }.joined(separator: "\n\n")
    }

    static func serialize(_ block: MarkdownBlock, media: [String: WPMedia]) -> String? {
        switch block {
        case .paragraph(let text):
            return "<!-- wp:paragraph -->\n<p>\(inline(text))</p>\n<!-- /wp:paragraph -->"

        case .heading(let level, let text):
            let attributes = level == 2 ? "" : " {\"level\":\(level)}"
            return "<!-- wp:heading\(attributes) -->\n<h\(level) class=\"wp-block-heading\">\(inline(text))</h\(level)>\n<!-- /wp:heading -->"

        case .list(let ordered, let items):
            guard !items.isEmpty else { return nil }
            let open = ordered
                ? "<!-- wp:list {\"ordered\":true} -->\n<ol class=\"wp-block-list\">"
                : "<!-- wp:list -->\n<ul class=\"wp-block-list\">"
            let close = ordered ? "</ol>\n<!-- /wp:list -->" : "</ul>\n<!-- /wp:list -->"
            let itemHTML = items.map { item -> String in
                let nested = serialize(item.children, media: media)
                return "<!-- wp:list-item -->\n<li>\(inline(item.text))\(nested)</li>\n<!-- /wp:list-item -->"
            }.joined(separator: "\n\n")
            return open + itemHTML + close

        case .quote(let inner):
            let innerHTML = serialize(inner, media: media)
            return "<!-- wp:quote -->\n<blockquote class=\"wp-block-quote\">\(innerHTML)</blockquote>\n<!-- /wp:quote -->"

        case .code(let code):
            return "<!-- wp:code -->\n<pre class=\"wp-block-code\"><code>\(HTMLText.escapeText(code))</code></pre>\n<!-- /wp:code -->"

        case .separator:
            return "<!-- wp:separator -->\n<hr class=\"wp-block-separator has-alpha-channel-opacity\"/>\n<!-- /wp:separator -->"

        case .embed(let url, let type, let provider):
            // Entspricht der Ausgabe von core/embed (save): Figure-Klassen aus Typ und Anbieter, URL im Wrapper.
            let attributes = "{\"url\":\"\(jsonEscape(url))\",\"type\":\"\(type)\",\"providerNameSlug\":\"\(provider)\",\"responsive\":true}"
            let classes = "wp-block-embed is-type-\(type) is-provider-\(provider) wp-block-embed-\(provider)"
            return "<!-- wp:embed \(attributes) -->\n<figure class=\"\(classes)\"><div class=\"wp-block-embed__wrapper\">\n\(HTMLText.escapeText(url))\n</div></figure>\n<!-- /wp:embed -->"

        case .image(let alt, let url, let caption):
            let src: String
            var mediaID: Int?
            if url.hasPrefix(Gutenberg.imageScheme) {
                let key = String(url.dropFirst(Gutenberg.imageScheme.count))
                guard let item = media[key] else { return nil }
                src = item.sourceURL.absoluteString
                mediaID = item.id
            } else if url.lowercased().hasPrefix("https://") || url.lowercased().hasPrefix("http://") {
                src = url
            } else {
                return nil
            }
            let comment: String
            let imgClass: String
            if let mediaID {
                comment = "<!-- wp:image {\"id\":\(mediaID),\"sizeSlug\":\"large\",\"linkDestination\":\"none\"} -->"
                imgClass = " class=\"wp-image-\(mediaID)\""
            } else {
                comment = "<!-- wp:image {\"sizeSlug\":\"large\",\"linkDestination\":\"none\"} -->"
                imgClass = ""
            }
            var figure = "<figure class=\"wp-block-image size-large\"><img src=\"\(HTMLText.escapeAttribute(src))\" alt=\"\(HTMLText.escapeAttribute(alt))\"\(imgClass)/>"
            if let caption, !caption.trimmingCharacters(in: .whitespaces).isEmpty {
                figure += "<figcaption class=\"wp-element-caption\">\(inline(caption))</figcaption>"
            }
            figure += "</figure>"
            return comment + "\n" + figure + "\n<!-- /wp:image -->"
        }
    }

    /// Für JSON-Attribute in Block-Kommentaren: `"`, `\` escapen, `--` und `<`/`>` unicode-maskieren wie Gutenberg.
    static func jsonEscape(_ text: String) -> String {
        var result = ""
        for character in text {
            switch character {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "<": result += "\\u003c"
            case ">": result += "\\u003e"
            case "&": result += "\\u0026"
            default: result.append(character)
            }
        }
        return result.replacingOccurrences(of: "--", with: "\\u002d\\u002d")
    }

    static func inline(_ text: String) -> String {
        InlineRenderer.render(Array(text))
    }
}

// MARK: - Inline-Markdown

enum InlineRenderer {
    static let escapable: Set<Character> = ["\\", "`", "*", "_", "{", "}", "[", "]", "(", ")", "#", "+", "-", ".", "!", ">", "<", "|", "~"]

    static func render(_ s: [Character]) -> String {
        var out = ""
        var i = 0
        while i < s.count {
            let c = s[i]

            // Backslash-Escape
            if c == "\\", i + 1 < s.count, escapable.contains(s[i + 1]) {
                out += HTMLText.escapeText(String(s[i + 1]))
                i += 2
                continue
            }

            // `code`
            if c == "`", let end = find("`", in: s, from: i + 1), end > i + 1 {
                out += "<code>" + HTMLText.escapeText(String(s[(i + 1)..<end])) + "</code>"
                i = end + 1
                continue
            }

            // **fett** / __fett__
            if c == "*" || c == "_", i + 1 < s.count, s[i + 1] == c,
               canOpen(s, at: i, length: 2, marker: c),
               let end = findDouble(c, in: s, from: i + 2), end > i + 2 {
                out += "<strong>" + render(Array(s[(i + 2)..<end])) + "</strong>"
                i = end + 2
                continue
            }

            // *kursiv* / _kursiv_
            if c == "*" || c == "_", canOpen(s, at: i, length: 1, marker: c),
               let end = findSingle(c, in: s, from: i + 1), end > i + 1 {
                out += "<em>" + render(Array(s[(i + 1)..<end])) + "</em>"
                i = end + 1
                continue
            }

            // [Text](url)
            if c == "[", let close = matchingBracket(s, from: i), close + 1 < s.count, s[close + 1] == "(",
               let paren = find(")", in: s, from: close + 2) {
                let label = Array(s[(i + 1)..<close])
                let target = String(s[(close + 2)..<paren]).trimmingCharacters(in: .whitespaces)
                let href = target.split(separator: " ").first.map(String.init) ?? target
                if !href.isEmpty {
                    if isSafeLinkTarget(href) {
                        out += "<a href=\"\(HTMLText.escapeAttribute(href))\">\(render(label))</a>"
                    } else {
                        // Unsichere Ziele (javascript:, data:, …) → nur der Linktext.
                        out += render(label)
                    }
                    i = paren + 1
                    continue
                }
            }

            out += HTMLText.escapeText(String(c))
            i += 1
        }
        return out
    }

    /// Erlaubt nur http(s), mailto, relative Pfade und Sprungmarken (#…) als Linkziel.
    public static func isSafeLinkTarget(_ href: String) -> Bool {
        let target = href.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return false }
        // Steuerzeichen (z. B. Tab/Zeilenumbruch in "java\tscript:") nie durchlassen.
        if target.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) { return false }
        if target.hasPrefix("#") || target.hasPrefix("/") || target.hasPrefix("?") || target.hasPrefix(".") {
            // "//host" ist protokoll-relativ → wie https behandeln, ist erlaubt.
            return true
        }
        // Schema = alles vor dem ersten ":", sofern vor "/", "?" oder "#".
        if let colon = target.firstIndex(of: ":") {
            let head = target[..<colon]
            if !head.contains(where: { $0 == "/" || $0 == "?" || $0 == "#" }) {
                let scheme = head.lowercased()
                return scheme == "http" || scheme == "https" || scheme == "mailto"
            }
        }
        return true   // relativer Pfad wie "seite.html" oder "ordner/datei"
    }

    static func find(_ character: Character, in s: [Character], from start: Int) -> Int? {
        var j = start
        while j < s.count {
            if s[j] == character { return j }
            j += 1
        }
        return nil
    }

    static func canOpen(_ s: [Character], at i: Int, length: Int, marker: Character) -> Bool {
        let next = i + length
        guard next < s.count, !s[next].isWhitespace else { return false }
        if marker == "_", i > 0, s[i - 1].isLetter || s[i - 1].isNumber { return false }
        return true
    }

    static func findDouble(_ marker: Character, in s: [Character], from start: Int) -> Int? {
        var j = start
        while j + 1 < s.count {
            if s[j] == "`", let end = find("`", in: s, from: j + 1) { j = end + 1; continue }
            if s[j] == marker, s[j + 1] == marker, j > start, !s[j - 1].isWhitespace {
                return j
            }
            j += 1
        }
        return nil
    }

    static func findSingle(_ marker: Character, in s: [Character], from start: Int) -> Int? {
        var j = start
        while j < s.count {
            if s[j] == "`", let end = find("`", in: s, from: j + 1) { j = end + 1; continue }
            if s[j] == marker {
                if j + 1 < s.count, s[j + 1] == marker {
                    // **…** innerhalb von *…* überspringen
                    if let end = findDouble(marker, in: s, from: j + 2) { j = end + 2 } else { j += 2 }
                    continue
                }
                let afterOK = marker != "_" || j + 1 >= s.count || !(s[j + 1].isLetter || s[j + 1].isNumber)
                if j > start, !s[j - 1].isWhitespace, afterOK { return j }
            }
            j += 1
        }
        return nil
    }

    static func matchingBracket(_ s: [Character], from start: Int) -> Int? {
        var depth = 0
        var j = start
        while j < s.count {
            if s[j] == "[" { depth += 1 }
            if s[j] == "]" {
                depth -= 1
                if depth == 0 { return j }
            }
            j += 1
        }
        return nil
    }
}
