import Foundation

/// Ein Vorschlag von Claude, zerlegt in absatzweise Änderungsblöcke, die einzeln übernommen werden können.
///
/// Verglichen wird exakt (Wörter und Leerraum als eigene Einheiten), damit gilt:
/// alle Blöcke übernommen == `proposed`, keiner übernommen == `original` – auch wenn sich nur Absatzumbrüche ändern.
/// Alle Änderungen innerhalb desselben Absatzes des Originals bilden einen Block; über Absatzgrenzen wird nur
/// zusammengefasst, wenn eine Änderung die Grenze selbst überspannt.
public struct SuggestionReview: Sendable {

    public struct Hunk: Identifiable, Sendable, Hashable {
        public let id: Int
        /// Exakter Ausschnitt des Originals, den der Block ersetzt (leer = reine Einfügung).
        public let removed: String
        /// Exakter Ersatztext aus dem Vorschlag (leer = reine Streichung).
        public let inserted: String
        /// Absatz des Originals (0-basiert), in dem der Block beginnt.
        public let paragraphIndex: Int
        /// Feine, wortweise Darstellung innerhalb des Blocks (gleich/entfernt/eingefügt).
        public let parts: [TextDiff.Segment]
    }

    public enum Segment: Sendable, Hashable {
        case equal(String)
        case change(Hunk)
    }

    public let original: String
    public let proposed: String
    public let segments: [Segment]

    public var hunks: [Hunk] {
        segments.compactMap { if case .change(let hunk) = $0 { return hunk } else { return nil } }
    }

    public var hasChanges: Bool { segments.contains { if case .change = $0 { return true } else { return false } } }

    public init(original: String, proposed: String) {
        self.original = original
        self.proposed = proposed
        self.segments = Self.build(TextDiff.diff(tokens: Self.exactTokens(original), Self.exactTokens(proposed)))
    }

    /// Text mit den angenommenen Blöcken (IDs aus `hunks`); alle übrigen Stellen bleiben wie im Original.
    public func applying(accepted: Set<Int>) -> String {
        var result = ""
        for segment in segments {
            switch segment {
            case .equal(let text): result += text
            case .change(let hunk): result += accepted.contains(hunk.id) ? hunk.inserted : hunk.removed
            }
        }
        return result
    }

    // MARK: Intern

    /// Wörter und Leerraum-Läufe als getrennte Einheiten; Schlüssel = exakter Text.
    static func exactTokens(_ text: String) -> [TextDiff.Token] {
        var result: [TextDiff.Token] = []
        var index = text.startIndex
        while index < text.endIndex {
            let isSpace = text[index].isWhitespace
            let end = text[index...].firstIndex(where: { $0.isWhitespace != isSpace }) ?? text.endIndex
            let piece = text[index..<end]
            result.append(TextDiff.Token(key: piece, text: piece))
            index = end
        }
        return result
    }

    static func containsParagraphBreak(_ text: String) -> Bool {
        text.range(of: #"\n[ \t]*\n"#, options: .regularExpression) != nil
    }

    static func paragraphBreaks(in text: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: #"\n\s*\n"#) else { return 0 }
        return regex.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    private static func build(_ diff: [TextDiff.Segment]) -> [Segment] {
        var result: [Segment] = []
        var consumedOriginal = ""
        var open: (start: String, parts: [TextDiff.Segment], removed: String, inserted: String)?
        var pendingEqual = ""
        var nextID = 0

        func close() {
            guard let hunk = open else { return }
            result.append(.change(Hunk(id: nextID, removed: hunk.removed, inserted: hunk.inserted,
                                       paragraphIndex: paragraphBreaks(in: hunk.start), parts: hunk.parts)))
            nextID += 1
            open = nil
        }

        for segment in diff {
            switch segment.kind {
            case .equal:
                pendingEqual += segment.text
            case .removed, .inserted:
                if open != nil, !pendingEqual.isEmpty {
                    if containsParagraphBreak(pendingEqual) {
                        close()
                        result.append(.equal(pendingEqual))
                        consumedOriginal += pendingEqual
                    } else {
                        open?.parts.append(TextDiff.Segment(kind: .equal, text: pendingEqual))
                        open?.removed += pendingEqual
                        open?.inserted += pendingEqual
                        consumedOriginal += pendingEqual
                    }
                    pendingEqual = ""
                } else if open == nil, !pendingEqual.isEmpty {
                    result.append(.equal(pendingEqual))
                    consumedOriginal += pendingEqual
                    pendingEqual = ""
                }
                if open == nil { open = (consumedOriginal, [], "", "") }
                open?.parts.append(segment)
                if segment.kind == .removed {
                    open?.removed += segment.text
                    consumedOriginal += segment.text
                } else {
                    open?.inserted += segment.text
                }
            }
        }
        close()
        if !pendingEqual.isEmpty { result.append(.equal(pendingEqual)) }
        return result
    }
}
