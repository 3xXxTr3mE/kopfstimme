import Foundation

/// Ein formatierbarer Bereich im Markdown-Text – für den formatierten Editor.
/// Bereiche zählen in UTF-16 (wie `NSString`/`NSRange`), damit die App sie direkt auf ihren Text legen kann.
/// Der Text selbst wird nie verändert: Markdown bleibt die Quelle, Bereiche sind reine Darstellung.
public struct MarkdownSpan: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// Ganze Überschriftenzeile (ohne Zeilenumbruch), `level` 1…6.
        case heading(level: Int)
        /// **fett** – nur der Inhalt, ohne Sterne.
        case bold
        /// *kursiv* / _kursiv_ – nur der Inhalt.
        case italic
        /// Sichtbarer Text eines Links `[Text](…)`.
        case linkText
        /// Listenmarker (`-`, `*`, `+`, `1.`, `1)`).
        case listMarker
        /// Ganze Zitatzeile (`> …`).
        case quote
        /// Code: Zeilen in ``` ```-Blöcken samt Zaun bzw. Inline-`code`.
        case code
        /// Zeile, die nur aus einem Bild besteht (`![Alt](…)`), z. B. ein Foto des Entwurfs.
        case photo
        /// Markdown-Zeichen, die gedämpft dargestellt werden (Rauten, Sterne, Klammern, Adresse, `>`).
        case syntax
    }

    public let kind: Kind
    /// Start in UTF-16-Einheiten.
    public let location: Int
    /// Länge in UTF-16-Einheiten (immer > 0).
    public let length: Int

    public init(kind: Kind, location: Int, length: Int) {
        self.kind = kind
        self.location = location
        self.length = length
    }

    public var upperBound: Int { location + length }
}

/// Zerlegt Markdown in formatierbare Bereiche (Überschrift, fett, kursiv, Link, Liste, Zitat, Code, Foto).
public enum MarkdownSpans {
    /// Ab dieser Länge (UTF-16) nur noch Zeilenformate (Überschrift, Liste, Zitat, Code, Foto), kein Inline-Styling.
    public static let defaultInlineLimit = 30_000

    /// Alle Bereiche, nach Start sortiert. Inhalte von Code-Blöcken und Inline-Code bekommen keine weiteren Formate.
    public static func scan(_ text: String, inlineLimit: Int = defaultInlineLimit) -> [MarkdownSpan] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard full.length > 0 else { return [] }
        var spans: [MarkdownSpan] = []
        func add(_ kind: MarkdownSpan.Kind, _ range: NSRange) {
            guard range.location != NSNotFound, range.length > 0 else { return }
            spans.append(MarkdownSpan(kind: kind, location: range.location, length: range.length))
        }

        // 1. Code-Blöcke (``` … ```): Zeile für Zeile, ein offener Zaun reicht bis zum Ende.
        var codeRanges: [NSRange] = []
        var inFence = false
        ns.enumerateSubstrings(in: full, options: [.byLines, .substringNotRequired]) { _, lineRange, _, _ in
            let line = ns.substring(with: lineRange)
            let isFence = line.trimmingCharacters(in: .whitespaces).hasPrefix("```")
            if inFence || isFence {
                codeRanges.append(lineRange)
                add(.code, lineRange)
                if isFence { add(.syntax, lineRange) }
            }
            if isFence { inFence.toggle() }
        }
        func inCode(_ range: NSRange) -> Bool {
            codeRanges.contains { NSIntersectionRange($0, range).length > 0 }
        }

        // 2. Zeilenformate.
        for match in heading.matches(in: text, range: full) where !inCode(match.range) {
            add(.heading(level: match.range(at: 1).length), match.range)
            add(.syntax, match.range(at: 1))
        }
        for match in quote.matches(in: text, range: full) where !inCode(match.range) {
            add(.quote, match.range)
            add(.syntax, match.range(at: 1))
        }
        for match in listMarker.matches(in: text, range: full) where !inCode(match.range) {
            add(.listMarker, match.range(at: 1))
        }
        var photoRanges: [NSRange] = []
        for match in photoLine.matches(in: text, range: full) where !inCode(match.range) {
            add(.photo, match.range)
            photoRanges.append(match.range)
        }

        guard full.length <= inlineLimit else { return sorted(spans) }

        // 3. Inline-Code zuerst – darin wird nichts weiter formatiert.
        for match in inlineCode.matches(in: text, range: full) where !inCode(match.range) {
            add(.code, match.range)
            add(.syntax, match.range(at: 1))
            add(.syntax, match.range(at: 3))
            codeRanges.append(match.range)
        }

        // 4. Fett, kursiv, Links.
        for match in bold.matches(in: text, range: full) where !inCode(match.range) {
            add(.bold, match.range(at: 2))
            add(.syntax, match.range(at: 1))
            add(.syntax, match.range(at: 3))
        }
        for match in italic.matches(in: text, range: full) where !inCode(match.range) {
            add(.italic, match.range(at: 2))
            add(.syntax, match.range(at: 1))
            add(.syntax, match.range(at: 3))
        }
        for match in link.matches(in: text, range: full) where !inCode(match.range) {
            let isPhoto = photoRanges.contains { NSIntersectionRange($0, match.range).length > 0 }
            // Klammern und Adresse gedämpft, der Text (bzw. Alt-Text eines Fotos) bleibt lesbar.
            let textRange = match.range(at: 1)
            add(.syntax, NSRange(location: match.range.location, length: textRange.location - match.range.location))
            add(.syntax, NSRange(location: NSMaxRange(textRange), length: NSMaxRange(match.range) - NSMaxRange(textRange)))
            if !isPhoto { add(.linkText, textRange) }
        }
        return sorted(spans)
    }

    private static func sorted(_ spans: [MarkdownSpan]) -> [MarkdownSpan] {
        spans.sorted { ($0.location, $0.length) < ($1.location, $1.length) }
    }

    // NSRegularExpression ist unveränderlich und thread-sicher.
    nonisolated(unsafe) private static let heading = try! NSRegularExpression(
        pattern: "^(#{1,6})[ \\t]+.*$", options: [.anchorsMatchLines])
    nonisolated(unsafe) private static let quote = try! NSRegularExpression(
        pattern: "^[ \\t]*(>[ \\t]?).*$", options: [.anchorsMatchLines])
    nonisolated(unsafe) private static let listMarker = try! NSRegularExpression(
        pattern: "^[ \\t]*([-*+]|\\d{1,3}[.)])[ \\t]", options: [.anchorsMatchLines])
    nonisolated(unsafe) private static let photoLine = try! NSRegularExpression(
        pattern: "^[ \\t]*!\\[[^\\]\\n]*\\]\\([^)\\n]*\\)[ \\t]*$", options: [.anchorsMatchLines])
    nonisolated(unsafe) private static let inlineCode = try! NSRegularExpression(
        pattern: "(`)([^`\\n]+)(`)")
    nonisolated(unsafe) private static let bold = try! NSRegularExpression(
        pattern: "(\\*\\*|__)(?=\\S)(.+?)(?<=\\S)(\\1)")
    nonisolated(unsafe) private static let italic = try! NSRegularExpression(
        pattern: "(?<![*\\w])([*_])(?![*_\\s])(.+?)(?<![*_\\s])(\\1)(?![*\\w])")
    nonisolated(unsafe) private static let link = try! NSRegularExpression(
        pattern: "!?\\[([^\\]\\n]+)\\]\\([^)\\n]*\\)")
}
