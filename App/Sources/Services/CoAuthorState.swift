import Foundation
import KopfstimmeKit

/// Was Claude als Co-Autor gerade vorschlägt. Nichts davon steht schon im Text – erst „Übernehmen“ ändert ihn.
/// Liegt nur im Arbeitsspeicher der Pipeline (kein SwiftData-/CloudKit-Feld).
struct CoAuthorSuggestion: Identifiable, Sendable {
    enum Kind: Sendable, Equatable {
        case organize, polish, integrate, rewrite(QuickRewrite)

        /// „Ordnen“, „Polieren“ … – für Kapsel, Verlauf und Ansagen.
        var label: String {
            switch self {
            case .organize: "Ordnen"
            case .polish: "Polieren"
            case .integrate: "Einbauen"
            case .rewrite(let kind): kind.label
            }
        }

        /// Anlass im Versionsverlauf vor der Übernahme.
        var historyLabel: String {
            switch self {
            case .organize: "Vor dem Ordnen"
            case .polish: "Vor dem Polieren"
            case .integrate: "Vor dem Einbauen"
            case .rewrite: "Vor dem Umschreiben"
            }
        }
    }

    let id = UUID()
    let kind: Kind
    /// Text zum Zeitpunkt der Anfrage – passt `draft.markdown` nicht mehr dazu, ist der Vorschlag veraltet.
    let original: String
    let proposed: String
    let review: SuggestionReview
    /// Antwort auf diese Frage – nach der Übernahme ist sie erledigt.
    var questionID: UUID?

    init(kind: Kind, original: String, proposed: String, questionID: UUID? = nil) {
        self.kind = kind
        self.original = original
        self.proposed = proposed
        self.review = SuggestionReview(original: original, proposed: proposed)
        self.questionID = questionID
    }
}

/// Fokus einer Co-Autor-Aktion samt UTF-16-Offset der Markierung (macht mehrfach vorkommende Sätze eindeutig).
struct CoAuthorTarget: Sendable {
    var focus: CoAuthorFocus
    var passageOffset: Int?

    init(_ focus: CoAuthorFocus, passageOffset: Int? = nil) {
        self.focus = focus
        self.passageOffset = passageOffset
    }

    static let whole = CoAuthorTarget(.whole)
}

/// „Weiter“: neue Absätze, die an der Schreibmarke eingefügt würden – als Karte, bis du sie übernimmst.
struct ContinuationProposal: Identifiable, Sendable {
    let id = UUID()
    /// Text zum Zeitpunkt der Anfrage (Einfügen nur, solange er unverändert ist).
    let original: String
    let target: CoAuthorTarget
    var focus: CoAuthorFocus { target.focus }
    /// Wächst beim Streamen.
    var text: String
    var isComplete: Bool

    /// Der Text nach dem Einfügen.
    var resulting: String {
        StyleEngine.inserting(text, into: original, at: focus, passageOffset: target.passageOffset)
    }

    /// Index des Absatzes (gezählt wie `CoAuthorLayout.blocks`), nach dem die Karte steht – `nil` = Textende.
    func anchorBlock(in blocks: [CoAuthorLayout.Block]) -> Int? {
        guard case .cursor(let offset) = focus else {
            if case .passage(let passage) = focus,
               let range = DraftPipeline.rewriteRange(for: focus, passageOffset: target.passageOffset, in: original)
                ?? original.range(of: passage) {
                return CoAuthorLayout.blockIndex(containing: range.upperBound, in: original, blocks: blocks)
            }
            return nil
        }
        let utf16 = original.utf16
        let clamped = min(max(0, offset), utf16.count)
        guard let index = utf16.index(utf16.startIndex, offsetBy: clamped, limitedBy: utf16.endIndex),
              let position = index.samePosition(in: original) else { return nil }
        return CoAuthorLayout.blockIndex(containing: position, in: original, blocks: blocks)
    }
}

/// Absätze eines Textes für die Kartenansicht – Fragen und Weiter-Vorschläge stehen zwischen ihnen.
enum CoAuthorLayout {
    struct Block: Identifiable, Hashable {
        let id: Int
        let text: String
        /// Bereich im Markdown (für Anker-Zuordnung).
        let range: Range<String.Index>
    }

    /// Absätze (getrennt durch Leerzeilen), ohne eine führende `# Titel`-Zeile (der Titel steht darüber).
    static func blocks(of markdown: String) -> [Block] {
        var result: [Block] = []
        var start = markdown.startIndex
        while start < markdown.endIndex {
            let separator = markdown.range(of: "\n\n", range: start..<markdown.endIndex)
            let end = separator?.lowerBound ?? markdown.endIndex
            let raw = markdown[start..<end]
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !(result.isEmpty && trimmed.hasPrefix("# ") && !trimmed.contains("\n")) {
                result.append(Block(id: result.count, text: trimmed, range: start..<end))
            }
            guard let separator else { break }
            start = separator.upperBound
        }
        return result
    }

    /// Absatz, in dem (bzw. vor dem) die Position liegt.
    static func blockIndex(containing position: String.Index, in markdown: String, blocks: [Block]) -> Int? {
        guard !blocks.isEmpty else { return nil }
        if let hit = blocks.first(where: { $0.range.contains(position) || $0.range.upperBound == position }) {
            return hit.id
        }
        // Zwischen zwei Absätzen (Leerzeile): der davor.
        return blocks.last(where: { $0.range.upperBound <= position })?.id ?? blocks.first?.id
    }

    /// Fragen je Absatz: Anker gefunden → nach diesem Absatz, sonst ans Textende (`nil`).
    static func questionPlacement(_ questions: [TextQuestion], in markdown: String,
                                  blocks: [Block]) -> [Int?: [TextQuestion]] {
        var placement: [Int?: [TextQuestion]] = [:]
        for question in questions {
            var target: Int?
            if let range = question.anchorRange(in: markdown) {
                target = blockIndex(containing: range.lowerBound, in: markdown, blocks: blocks)
            }
            placement[target, default: []].append(question)
        }
        return placement
    }
}
