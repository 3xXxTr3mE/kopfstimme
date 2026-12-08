import Foundation

/// Worauf eine Co-Autor-Aktion wirkt.
public enum CoAuthorFocus: Sendable, Equatable {
    /// Der ganze Text.
    case whole
    /// Eine markierte Stelle (wörtlich aus dem Markdown).
    case passage(String)
    /// Die Schreibmarke als UTF-16-Offset im Markdown.
    case cursor(Int)
}

/// Alles, was Claude für eine Co-Autor-Aktion braucht: der Text, der Titel, die Notizen zum Text und der Fokus.
public struct CoAuthorContext: Sendable, Equatable {
    /// Der komplette Markdown-Text (eine führende `# Titel`-Zeile bleibt bei allen Aktionen unangetastet).
    public var markdown: String
    public var title: String
    /// Notizen zum Text (das bisherige Briefing) – liest Claude bei jeder Aktion mit.
    public var briefing: Briefing?
    public var focus: CoAuthorFocus
    /// Bei `.passage`: UTF-16-Offset des Markierungsbeginns im Markdown. Kommt die Stelle mehrfach vor, entscheidet
    /// er, welche gemeint ist; ohne ihn ist eine mehrfach vorkommende Markierung mehrdeutig (`.ambiguousPassage`).
    public var passageOffset: Int?

    public init(markdown: String, title: String = "", briefing: Briefing? = nil, focus: CoAuthorFocus = .whole,
                passageOffset: Int? = nil) {
        self.markdown = markdown
        self.title = title
        self.briefing = briefing
        self.focus = focus
        self.passageOffset = passageOffset
    }
}

/// Eine Rückfrage von Claude zu einer Stelle im Text („Nachfragen“).
public struct TextQuestion: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID
    public var question: String
    /// Wörtlich zitierter Satz oder Teilsatz aus dem Text, nach dem die Antwort eingebaut werden soll.
    public var anchor: String
    /// Optionaler kurzer Hinweis, worauf die Frage zielt.
    public var hint: String?

    public init(id: UUID = UUID(), question: String, anchor: String, hint: String? = nil) {
        self.id = id
        self.question = question
        self.anchor = anchor
        self.hint = hint
    }

    /// Stelle des Ankers im Text: erst exakt, dann tolerant (Leerraum, typografische Anführungszeichen,
    /// Groß/Klein, Markdown-Hervorhebungen); `nil`, wenn er nicht (mehr) vorkommt.
    public func anchorRange(in markdown: String) -> Range<String.Index>? {
        let needle = anchor.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        if let exact = markdown.range(of: needle) { return exact }
        if let found = Self.normalizedRange(of: needle, in: markdown) { return found }
        let trimmedEnd = needle.trimmingCharacters(in: CharacterSet(charactersIn: ".!?…:;,"))
        guard trimmedEnd.count >= 3, trimmedEnd != needle else { return nil }
        return Self.normalizedRange(of: trimmedEnd, in: markdown)
    }

    /// Normalisiert ein Zeichen für den toleranten Vergleich; `nil` = Zeichen wird übersprungen.
    static func normalized(_ c: Character) -> Character? {
        switch c {
        case "*", "_": return nil
        case "„", "“", "”", "»", "«", "\u{201F}": return "\""
        case "‚", "‘", "’", "›", "‹": return "'"
        case "–", "—": return "-"
        default:
            if c.isWhitespace { return " " }
            return Character(String(c).lowercased())
        }
    }

    static func normalizedRange(of needle: String, in text: String) -> Range<String.Index>? {
        // Normalisierte Zeichen mit Rückverweis auf das Original; Leerraum-Läufe zu einem Leerzeichen.
        var chars: [Character] = []
        var starts: [String.Index] = []
        var ends: [String.Index] = []
        var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(after: index)
            if let n = normalized(text[index]) {
                if n == " ", chars.last == " " {
                    ends[ends.count - 1] = next
                } else {
                    chars.append(n)
                    starts.append(index)
                    ends.append(next)
                }
            }
            index = next
        }
        var pattern: [Character] = []
        for c in needle {
            guard let n = normalized(c) else { continue }
            if n == " ", pattern.last == " " { continue }
            pattern.append(n)
        }
        while pattern.first == " " { pattern.removeFirst() }
        while pattern.last == " " { pattern.removeLast() }
        guard !pattern.isEmpty, pattern.count <= chars.count else { return nil }
        outer: for start in 0...(chars.count - pattern.count) {
            for offset in 0..<pattern.count where chars[start + offset] != pattern[offset] {
                continue outer
            }
            return starts[start]..<ends[start + pattern.count - 1]
        }
        return nil
    }
}
