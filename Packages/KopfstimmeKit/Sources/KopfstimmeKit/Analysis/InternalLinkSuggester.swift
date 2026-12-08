import Foundation

/// Vorschlag, einen eigenen älteren Beitrag im Text zu verlinken.
public struct InternalLinkSuggestion: Sendable, Equatable, Identifiable, Codable {
    public var id: Int { postID }
    public var postID: Int
    public var postTitle: String
    public var url: URL
    /// Wörtlich im eigenen Text vorkommende Stelle, die zum Link wird.
    public var anchor: String
    /// Höher = passender (relativ, nur zum Sortieren).
    public var score: Double

    public init(postID: Int, postTitle: String, url: URL, anchor: String, score: Double) {
        self.postID = postID
        self.postTitle = postTitle
        self.url = url
        self.anchor = anchor
        self.score = score
    }
}

/// Findet passende eigene Beiträge und eine natürliche Ankerstelle im Text – lokal, ohne Claude.
///
/// Ranking: TF-IDF/Kosinus (wie „Passt dazu“). Anker: kurze Wortgruppe (1–4 Wörter) im Fließtext,
/// deren Rand-Wörter im Titel oder in den Kernbegriffen des Zielbeitrags vorkommen (Flexion tolerant).
/// Überschriften, Bilder, bestehende Links, URLs und Code sind tabu.
public enum InternalLinkSuggester {

    public static func suggestions(for markdown: String, title: String?, corpus: [WPPost],
                                   excludingPostID: Int? = nil, limit: Int = 5,
                                   minimumSimilarity: Double = 0.04) -> [InternalLinkSuggestion] {
        let markdown = normalizeNewlines(markdown)
        guard limit > 0, !corpus.isEmpty,
              !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }

        let linked = linkedURLKeys(in: markdown)
        let candidates = corpus.filter { post in
            guard let link = post.link, post.id != excludingPostID else { return false }
            return !linked.contains(urlKey(link))
        }
        guard !candidates.isEmpty else { return [] }

        let segments = eligibleSegments(in: markdown)
        let words = wordRuns(in: markdown, segments: segments)
        guard !words.isEmpty else { return [] }

        let bodyText = segments.map { String(markdown[$0]) }.joined(separator: " ")
        let queryTitle = title ?? firstHeading(in: markdown) ?? ""
        let documents = candidates.map { TextSimilarity.Document(title: $0.title, text: $0.plainText) }
        let ranked = TextSimilarity.rank(queryTitle: queryTitle, queryText: bodyText, documents: documents)

        var used: [Range<String.Index>] = []
        var usedAnchors: Set<String> = []
        var results: [InternalLinkSuggestion] = []
        for hit in ranked where hit.score >= minimumSimilarity {
            let post = candidates[hit.index]
            guard let url = post.link else { continue }
            let titleTokens = Set(TextSimilarity.tokenize(post.title))
            let keyTerms = Set(keyTerms(of: post, excluding: titleTokens))
            guard let anchor = bestAnchor(in: markdown, runs: words, titleTokens: titleTokens, keyTerms: keyTerms,
                                          avoiding: used, avoidingTexts: usedAnchors)
            else { continue }
            used.append(anchor.range)
            let text = String(markdown[anchor.range])
            usedAnchors.insert(text.lowercased())
            results.append(InternalLinkSuggestion(postID: post.id, postTitle: post.title, url: url, anchor: text,
                                                  score: hit.score * (1 + min(anchor.quality, 6) / 6)))
        }
        return Array(results.sorted { $0.score > $1.score }.prefix(limit))
    }

    /// Setzt `[anchor](url)` an der ersten erlaubten Fundstelle (ganze Wörter). nil, wenn keine gefunden.
    /// Zeilenenden im Ergebnis sind auf `\n` vereinheitlicht.
    public static func insert(_ suggestion: InternalLinkSuggestion, into markdown: String) -> String? {
        let markdown = normalizeNewlines(markdown)
        let anchor = suggestion.anchor
        guard !anchor.isEmpty else { return nil }
        for segment in eligibleSegments(in: markdown) {
            var start = segment.lowerBound
            while start < segment.upperBound,
                  let hit = markdown.range(of: anchor, range: start..<segment.upperBound) {
                if isWordBoundary(markdown, before: hit.lowerBound), isWordBoundary(markdown, after: hit.upperBound) {
                    var result = markdown
                    result.replaceSubrange(hit, with: "[\(anchor)](\(markdownDestination(suggestion.url)))")
                    return result
                }
                start = markdown.index(after: hit.lowerBound)
            }
        }
        return nil
    }

    /// CRLF und einzelnes CR → LF. In Swift ist „\r\n“ *ein* Character – `firstIndex(of: "\n")` fände es nicht.
    static func normalizeNewlines(_ text: String) -> String {
        guard text.unicodeScalars.contains("\r") else { return text }
        return text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    /// URL als Markdown-Linkziel: Klammern und Leerzeichen prozent-kodiert, damit der Link nicht abbricht.
    static func markdownDestination(_ url: URL) -> String {
        url.absoluteString
            .replacingOccurrences(of: " ", with: "%20")
            .replacingOccurrences(of: "(", with: "%28")
            .replacingOccurrences(of: ")", with: "%29")
    }

    /// Normalisierte Schlüssel (Host ohne www + Pfad ohne Schrägstrich am Ende) aller URLs im Text.
    public static func linkedURLKeys(in text: String) -> Set<String> {
        guard let regex = RegexText.regex(#"https?://[^\s<>()\[\]"']+"#, options: [.caseInsensitive]) else { return [] }
        var keys: Set<String> = []
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let r = Range(match.range, in: text) else { continue }
            var raw = String(text[r])
            while let last = raw.last, ".,;:!?".contains(last) { raw.removeLast() }
            if let url = URL(string: raw) { keys.insert(urlKey(url)) }
        }
        return keys
    }

    static func urlKey(_ url: URL) -> String {
        var host = (url.host() ?? "").lowercased()
        if host.hasPrefix("www.") { host.removeFirst(4) }
        var path = url.path()
        while path.hasSuffix("/") { path.removeLast() }
        return host + path.lowercased()
    }

    // MARK: - Erlaubte Textbereiche

    /// Bereiche im Markdown, in denen ein Link gesetzt werden darf.
    static func eligibleSegments(in markdown: String) -> [Range<String.Index>] {
        var segments: [Range<String.Index>] = []
        var inFence = false
        var lineStart = markdown.startIndex
        while lineStart < markdown.endIndex {
            let lineEnd = markdown[lineStart...].firstIndex(of: "\n") ?? markdown.endIndex
            let line = markdown[lineStart..<lineEnd]
            let trimmed = line.drop { $0 == " " || $0 == "\t" }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
            } else if !inFence, !isProtectedLine(trimmed) {
                segments += freeRanges(in: markdown, line: lineStart..<lineEnd)
            }
            lineStart = lineEnd < markdown.endIndex ? markdown.index(after: lineEnd) : markdown.endIndex
        }
        return segments
    }

    private static func isProtectedLine(_ line: Substring) -> Bool {
        if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("![") || line.hasPrefix("<") { return true }
        if line.hasPrefix("    ") { return true }
        return false
    }

    /// Zeile ohne Links, Bilder, URLs und Inline-Code.
    private static func freeRanges(in text: String, line: Range<String.Index>) -> [Range<String.Index>] {
        let pattern = #"!?\[[^\]]*\]\([^)]*\)|<https?://[^>]*>|https?://[^\s)]+|`[^`]*`|\[TODO:[^\]]*\]"#
        guard let regex = RegexText.regex(pattern, options: [.caseInsensitive]) else { return [line] }
        var protected: [Range<String.Index>] = []
        for match in regex.matches(in: text, range: NSRange(line, in: text)) {
            if let r = Range(match.range, in: text) { protected.append(r) }
        }
        var free: [Range<String.Index>] = []
        var cursor = line.lowerBound
        for r in protected.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if cursor < r.lowerBound { free.append(cursor..<r.lowerBound) }
            cursor = max(cursor, r.upperBound)
        }
        if cursor < line.upperBound { free.append(cursor..<line.upperBound) }
        return free
    }

    private static func isWordBoundary(_ text: String, before index: String.Index) -> Bool {
        guard index > text.startIndex else { return true }
        let ch = text[text.index(before: index)]
        return !(ch.isLetter || ch.isNumber)
    }

    private static func isWordBoundary(_ text: String, after index: String.Index) -> Bool {
        guard index < text.endIndex else { return true }
        let ch = text[index]
        return !(ch.isLetter || ch.isNumber)
    }

    private static func firstHeading(in markdown: String) -> String? {
        for line in markdown.split(separator: "\n") where line.hasPrefix("# ") {
            return String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    // MARK: - Wörter und Anker

    struct Word {
        var range: Range<String.Index>
        /// Normalisiertes Suchwort (leer bei Stoppwörtern / zu kurz).
        var token: String
    }

    /// Wortfolgen ohne Satz- oder Bereichsgrenze dazwischen.
    static func wordRuns(in text: String, segments: [Range<String.Index>]) -> [[Word]] {
        var runs: [[Word]] = []
        for segment in segments {
            var current: [Word] = []
            var previousEnd: String.Index?
            text.enumerateSubstrings(in: segment, options: .byWords) { substring, range, _, _ in
                guard let substring else { return }
                if let previousEnd {
                    let gap = text[previousEnd..<range.lowerBound]
                    // Satzzeichen und Markdown-Zeichen trennen: Ein Anker über „**“, „_“, „`“ oder Klammern
                    // hinweg ergäbe kaputtes Markdown.
                    if gap.contains(where: { ".!?;:()\"„“–—*_`[]~".contains($0) }) {
                        if !current.isEmpty { runs.append(current) }
                        current = []
                    }
                }
                current.append(Word(range: range, token: TextSimilarity.tokenize(substring).first ?? ""))
                previousEnd = range.upperBound
            }
            if !current.isEmpty { runs.append(current) }
        }
        return runs
    }

    /// Die häufigsten Begriffe des Zielbeitrags (ohne Titelwörter).
    static func keyTerms(of post: WPPost, excluding: Set<String>, count: Int = 12) -> [String] {
        var counts: [String: Int] = [:]
        for t in TextSimilarity.tokenize(post.plainText) where !excluding.contains(t) && t.count >= 4 {
            counts[t, default: 0] += 1
        }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(count).map(\.key)
    }

    /// Gleiche Wörter oder Beugungsformen (gemeinsamer Anfang, höchstens 3 Zeichen Unterschied).
    static func matches(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let (short, long) = a.count <= b.count ? (a, b) : (b, a)
        return short.count >= 5 && long.count - short.count <= 3 && long.hasPrefix(short)
    }

    /// Wörter, die als Linkanker nichts taugen, auch wenn sie im Titel stehen (Ergänzung zu den Stoppwörtern).
    static let weakWords: Set<String> = [
        "als", "wie", "warum", "wieso", "jetzt", "immer", "heute", "früher", "gerade", "schon", "noch", "mehr",
        "viel", "viele", "ohne", "mein", "meine", "meinen", "meinem", "meiner", "dein", "deine", "einer", "einem",
        "einen", "zwei", "drei", "vier", "fünf", "mal", "steht", "stehen", "stand", "gibt", "geht", "gehen",
        "macht", "machen", "kann", "können", "muss", "müssen", "will", "wollen", "sein", "sind", "wird", "werden",
        "habe", "haben", "hatte", "beim", "eigentlich", "wirklich", "einfach", "ganz", "neue", "neuen", "neues",
        "erste", "ersten", "letzte", "letzten", "nach", "dabei", "darum", "damit", "dass", "diese", "dieser",
        "dieses", "etwas", "nichts", "alles", "selbst", "wieder", "weniger", "lange", "kurz", "gut", "gute"
    ]

    /// Taugt das Wort als (Teil-)Anker? Mindestens 4 Zeichen und kein Allerweltswort.
    static func isDistinctive(_ token: String) -> Bool {
        token.count >= 4 && !weakWords.contains(token)
    }

    private static func weight(_ token: String, title: Set<String>, keys: Set<String>) -> Double {
        guard !token.isEmpty, isDistinctive(token) else { return 0 }
        if title.contains(where: { matches($0, token) }) { return 2 }
        if keys.contains(where: { matches($0, token) }) { return 1 }
        return 0
    }

    static func bestAnchor(in text: String, runs: [[Word]], titleTokens: Set<String>, keyTerms: Set<String>,
                           avoiding used: [Range<String.Index>], avoidingTexts: Set<String>)
    -> (range: Range<String.Index>, quality: Double)? {
        var best: (range: Range<String.Index>, quality: Double)?
        for run in runs {
            let weights = run.map { weight($0.token, title: titleTokens, keys: keyTerms) }
            for start in run.indices where weights[start] > 0 {
                for end in start..<min(start + 4, run.count) where weights[end] > 0 {
                    let inner = weights[start...end]
                    let unmatchedContent = zip(run[start...end], inner).filter { !$0.0.token.isEmpty && $0.1 == 0 }.count
                    guard unmatchedContent <= 1 else { continue }
                    let total = inner.reduce(0, +)
                    // Mindestens ein Titelwort oder zwei Kernbegriffe.
                    guard total >= 2 else { continue }
                    let range = run[start].range.lowerBound..<run[end].range.upperBound
                    guard !used.contains(where: { $0.overlaps(range) }),
                          !avoidingTexts.contains(String(text[range]).lowercased()) else { continue }
                    let quality = total + 0.25 * Double(end - start) - Double(unmatchedContent)
                    if best == nil || quality > best!.quality { best = (range, quality) }
                }
            }
        }
        return best
    }
}
