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
    /// Ab dieser Länge (UTF-16) gar keine Bereiche mehr – riesige eingefügte Texte bleiben schlicht.
    public static let defaultHardLimit = 300_000

    /// Alle Bereiche, nach Start sortiert. Inhalte von Code-Blöcken und Inline-Code bekommen keine weiteren Formate.
    /// `***fett kursiv***` liefert für denselben Inhalt `.bold` und `.italic`; Verschachtelungen
    /// (`**fett *kursiv* fett**`) liefern überlappende Bereiche – die App kombiniert sie.
    public static func scan(
        _ text: String,
        inlineLimit: Int = defaultInlineLimit,
        hardLimit: Int = defaultHardLimit
    ) -> [MarkdownSpan] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard full.length > 0, full.length <= hardLimit else { return [] }
        var spans: [MarkdownSpan] = []
        func add(_ kind: MarkdownSpan.Kind, _ range: NSRange) {
            guard range.location != NSNotFound, range.length > 0 else { return }
            spans.append(MarkdownSpan(kind: kind, location: range.location, length: range.length))
        }

        // 1. Code-Blöcke: Zaun = Zeile mit höchstens drei Leerzeichen Einzug und ``` bzw. ~~~ (wie Gutenberg).
        //    Ein öffnender ```-Zaun darf danach keinen Backtick mehr haben (sonst ist es Inline-Code),
        //    ein schließender Zaun nur Leerraum. Ein offener Zaun reicht bis zum Ende.
        var fenceLines = SortedRanges()
        var openFence: Character?
        ns.enumerateSubstrings(in: full, options: [.byLines, .substringNotRequired]) { _, lineRange, _, _ in
            let line = ns.substring(with: lineRange)
            let fence = fenceMarker(in: line, closing: openFence)
            if openFence != nil || fence != nil {
                fenceLines.append(lineRange)
                add(.code, lineRange)
                if fence != nil { add(.syntax, lineRange) }
            }
            if let fence {
                openFence = openFence == nil ? fence : nil
            }
        }

        // 2. Zeilenformate.
        for match in heading.matches(in: text, range: full) where !fenceLines.intersects(match.range) {
            add(.heading(level: match.range(at: 1).length), match.range)
            add(.syntax, match.range(at: 1))
        }
        for match in quote.matches(in: text, range: full) where !fenceLines.intersects(match.range) {
            add(.quote, match.range)
            add(.syntax, match.range(at: 1))
        }
        for match in listMarker.matches(in: text, range: full) where !fenceLines.intersects(match.range) {
            add(.listMarker, match.range(at: 1))
        }
        var photoRanges = SortedRanges()
        for match in photoLine.matches(in: text, range: full) where !fenceLines.intersects(match.range) {
            add(.photo, match.range)
            photoRanges.append(match.range)
        }

        guard full.length <= inlineLimit else { return sorted(spans) }

        // 3. Inline-Code zuerst – darin wird nichts weiter formatiert.
        var inlineCodeRanges = SortedRanges()
        for match in inlineCode.matches(in: text, range: full) where !fenceLines.intersects(match.range) {
            add(.code, match.range)
            add(.syntax, match.range(at: 1))
            add(.syntax, match.range(at: 3))
            inlineCodeRanges.append(match.range)
        }
        func inCode(_ range: NSRange) -> Bool {
            fenceLines.intersects(range) || inlineCodeRanges.intersects(range)
        }

        // 4. Fett + kursiv (***…***), dann fett, kursiv, Links. Treffer von ***…*** sperren ihre Zeichen
        //    für die einfacheren Muster, damit keine verwaisten Sterne formatiert werden.
        var tripleRanges = SortedRanges()
        for match in boldItalic.matches(in: text, range: full) where !inCode(match.range) {
            add(.bold, match.range(at: 2))
            add(.italic, match.range(at: 2))
            add(.syntax, match.range(at: 1))
            add(.syntax, match.range(at: 3))
            tripleRanges.append(match.range)
        }
        for regex in [bold, boldUnderscore] {
            for match in regex.matches(in: text, range: full)
            where !inCode(match.range) && !tripleRanges.intersects(match.range) {
                add(.bold, match.range(at: 2))
                add(.syntax, match.range(at: 1))
                add(.syntax, match.range(at: 3))
            }
        }
        for match in italic.matches(in: text, range: full)
        where !inCode(match.range) && !tripleRanges.intersects(match.range) {
            add(.italic, match.range(at: 2))
            add(.syntax, match.range(at: 1))
            add(.syntax, match.range(at: 3))
        }
        for match in link.matches(in: text, range: full) where !inCode(match.range) {
            let isPhoto = photoRanges.intersects(match.range)
            // Klammern und Adresse gedämpft, der Text (bzw. Alt-Text eines Fotos) bleibt lesbar.
            let textRange = match.range(at: 1)
            add(.syntax, NSRange(location: match.range.location, length: textRange.location - match.range.location))
            add(.syntax, NSRange(location: NSMaxRange(textRange), length: NSMaxRange(match.range) - NSMaxRange(textRange)))
            if !isPhoto { add(.linkText, textRange) }
        }
        return sorted(spans)
    }

    /// Zaunzeichen (` oder ~), wenn `line` ein gültiger Zaun ist. Mit `closing` nur ein schließender Zaun derselben Art.
    static func fenceMarker(in line: String, closing: Character?) -> Character? {
        var rest = Substring(line)
        var indent = 0
        while let first = rest.first, first == " ", indent < 4 {
            indent += 1
            rest = rest.dropFirst()
        }
        guard indent <= 3, let marker = rest.first, marker == "`" || marker == "~" else { return nil }
        let run = rest.prefix { $0 == marker }
        guard run.count >= 3 else { return nil }
        let info = rest.dropFirst(run.count)
        if let closing {
            guard marker == closing else { return nil }
            return info.allSatisfy(\.isWhitespace) ? marker : nil
        }
        if marker == "`", info.contains("`") { return nil }
        return marker
    }

    private static func sorted(_ spans: [MarkdownSpan]) -> [MarkdownSpan] {
        spans.sorted { ($0.location, $0.length) < ($1.location, $1.length) }
    }

    /// Aufsteigend angehängte, nicht überlappende Bereiche mit Binärsuche – statt linearer Suche je Treffer.
    struct SortedRanges {
        private var ranges: [NSRange] = []

        mutating func append(_ range: NSRange) {
            if let last = ranges.last, range.location < NSMaxRange(last) {
                // Sicherheitsnetz: Reihenfolge halten, falls doch einmal unsortiert angehängt wird.
                ranges.append(range)
                ranges.sort { $0.location < $1.location }
            } else {
                ranges.append(range)
            }
        }

        /// Überschneidet `range` einen der Bereiche (mindestens ein gemeinsames Zeichen)?
        func intersects(_ range: NSRange) -> Bool {
            guard !ranges.isEmpty, range.length > 0 else { return false }
            // Erster Bereich, der nach `range.location` endet.
            var low = 0, high = ranges.count
            while low < high {
                let mid = (low + high) / 2
                if NSMaxRange(ranges[mid]) <= range.location { low = mid + 1 } else { high = mid }
            }
            return low < ranges.count && ranges[low].location < NSMaxRange(range)
        }
    }

    // NSRegularExpression ist unveränderlich und thread-sicher (Sendable).
    private static let heading = try! NSRegularExpression(
        pattern: "^(#{1,6})[ \\t]+.*$", options: [.anchorsMatchLines])
    private static let quote = try! NSRegularExpression(
        pattern: "^[ \\t]*(>[ \\t]?).*$", options: [.anchorsMatchLines])
    private static let listMarker = try! NSRegularExpression(
        pattern: "^[ \\t]*([-*+]|\\d{1,3}[.)])[ \\t]", options: [.anchorsMatchLines])
    private static let photoLine = try! NSRegularExpression(
        pattern: "^[ \\t]*!\\[[^\\]\\n]*\\]\\((?:[^()\\n]|\\([^()\\n]*\\))*\\)[ \\t]*$", options: [.anchorsMatchLines])
    private static let inlineCode = try! NSRegularExpression(
        pattern: "(`)([^`\\n]+)(`)")
    /// ***fett kursiv*** bzw. ___fett kursiv___.
    private static let boldItalic = try! NSRegularExpression(
        pattern: "(?<![\\\\*_\\w])(\\*\\*\\*|___)(?![\\s*_])(.+?)(?<![\\s\\\\*_])(\\1)(?![*_\\w])")
    /// **fett** – nicht nach einem Backslash.
    private static let bold = try! NSRegularExpression(
        pattern: "(?<![\\\\*])(\\*\\*)(?![\\s*])(.+?)(?<![\\s\\\\*])(\\*\\*)(?!\\*)")
    /// __fett__ – nur an Wortgrenzen (kein `__init__` in `self.__init__()`).
    private static let boldUnderscore = try! NSRegularExpression(
        pattern: "(?<![\\\\\\w_.])(__)(?![\\s_])(.+?)(?<![\\s\\\\_])(__)(?![\\w_(])")
    /// *kursiv* / _kursiv_ – nicht nach einem Backslash, nicht mitten im Wort.
    private static let italic = try! NSRegularExpression(
        pattern: "(?<![*_\\w\\\\])([*_])(?![*_\\s])(.+?)(?<![*_\\s\\\\])(\\1)(?![*_\\w])")
    /// Link bzw. Bild; die Adresse darf ein Klammerpaar enthalten (`https://x/(y)`).
    private static let link = try! NSRegularExpression(
        pattern: "!?\\[([^\\]\\n]+)\\]\\((?:[^()\\n]|\\([^()\\n]*\\))*\\)")
}
