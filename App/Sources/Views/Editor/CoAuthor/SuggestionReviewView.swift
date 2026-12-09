import SwiftUI
import KopfstimmeKit

/// „Bleistift“: Claudes Vorschlag im Text – eingefügt hinterlegt, entfernt durchgestrichen. Jeder Absatz mit
/// Änderungen lässt sich antippen und einzeln übernehmen oder verwerfen; die Kapsel unten übernimmt alles.
/// Nur lesbar – der Text ist gesperrt, bis du entschieden hast.
struct SuggestionReviewView: View {
    let suggestion: CoAuthorSuggestion
    /// Abgelehnte Änderungsblöcke (IDs aus `SuggestionReview.hunks`) – alle übrigen werden übernommen.
    @Binding var rejected: Set<Int>
    var bottomInset: CGFloat = 140

    @State private var selectedParagraph: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let paragraphs = Self.paragraphs(of: suggestion.review)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(paragraphs) { paragraph in
                    paragraphView(paragraph)
                }
            }
            // Gleiche Flucht wie der Text im Editor (TextEditor rückt Zeilen um 5 pt ein) und die Titelzeile darüber.
            .padding(.horizontal, 5)
            .frame(maxWidth: 620, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, bottomInset)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.top)
        .accessibilityLabel("Vorschlag von Claude: \(suggestion.kind.label)")
    }

    // MARK: Absätze

    @ViewBuilder
    private func paragraphView(_ paragraph: Paragraph) -> some View {
        if paragraph.hunkIDs.isEmpty {
            Text(paragraph.attributed(rejected: rejected))
                .font(Self.font(for: paragraph))
                .lineSpacing(6)
                .foregroundStyle(Paper.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let isSelected = selectedParagraph == paragraph.id
            let isRejected = paragraph.hunkIDs.isSubset(of: rejected)
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(reduceMotion ? nil : .snappy) {
                        selectedParagraph = isSelected ? nil : paragraph.id
                    }
                } label: {
                    Text(paragraph.attributed(rejected: rejected))
                        .font(Self.font(for: paragraph))
                        .lineSpacing(6)
                        .foregroundStyle(Paper.ink)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                        .padding(.horizontal, 8)
                        .background(isSelected ? Paper.inserted.opacity(0.35) : .clear,
                                    in: .rect(cornerRadius: 8))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, -8)
                .accessibilityLabel(paragraph.spokenDescription(rejected: rejected))
                .accessibilityHint(isRejected ? "Verworfen. Doppeltippen zum Ändern." : "Doppeltippen, um diese Änderung zu übernehmen oder zu verwerfen.")

                if isSelected {
                    HStack(spacing: 8) {
                        decisionButton("Übernehmen", systemImage: "checkmark", isOn: !isRejected) {
                            rejected.subtract(paragraph.hunkIDs)
                        }
                        decisionButton("Verwerfen", systemImage: "xmark", isOn: isRejected) {
                            rejected.formUnion(paragraph.hunkIDs)
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    private func decisionButton(_ title: String, systemImage: String, isOn: Bool,
                                action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy) { action() }
        } label: {
            Label(title, systemImage: systemImage)
                .font(.sans(.subheadline, weight: isOn ? .semibold : .regular))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .foregroundStyle(isOn ? Paper.ground : Paper.accentDeep)
                .background(isOn ? Paper.ink : .clear, in: .capsule)
                .overlay(Capsule().strokeBorder(isOn ? .clear : Paper.line))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private static func font(for paragraph: Paragraph) -> Font {
        switch paragraph.headingLevel {
        case 1?, 2?: .serif(.title3, weight: .bold)
        case .some: Paper.body(.headline)
        case nil: Paper.body()
        }
    }

    // MARK: Modell

    /// Ein sichtbarer Absatz: gleicher Text und Änderungsblöcke in Lesereihenfolge.
    struct Paragraph: Identifiable {
        enum Run {
            case text(String)
            case hunk(SuggestionReview.Hunk)
        }

        let id: Int
        var runs: [Run] = []

        var hunkIDs: Set<Int> {
            Set(runs.compactMap { if case .hunk(let hunk) = $0 { hunk.id } else { nil } })
        }

        var isBlank: Bool {
            runs.allSatisfy { run in
                if case .text(let text) = run { return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                return false
            }
        }

        /// Überschriftenebene (1–6), wenn der Absatz mit unverändertem `#`-Präfix beginnt.
        var headingLevel: Int? {
            guard case .text(let text)? = runs.first else { return nil }
            let trimmed = text.drop(while: \.isNewline)
            let level = trimmed.prefix(while: { $0 == "#" }).count
            guard (1...6).contains(level), trimmed.dropFirst(level).hasPrefix(" ") else { return nil }
            return level
        }

        func attributed(rejected: Set<Int>) -> AttributedString {
            var result = AttributedString()
            for (index, run) in runs.enumerated() {
                switch run {
                case .text(var text):
                    // Überschrift: Rauten weglassen, die Schrift zeigt die Ebene.
                    if index == 0, let level = headingLevel {
                        text = String(text.drop(while: \.isNewline).dropFirst(level + 1))
                    }
                    result += AttributedString(text)
                case .hunk(let hunk) where rejected.contains(hunk.id):
                    result += AttributedString(hunk.removed)
                case .hunk(let hunk) where Self.isScattered(hunk):
                    // Viele verstreute Wortänderungen lesen sich verschachtelt schlecht – dann alt, dann neu.
                    result += Self.removedPiece(hunk.removed)
                    if !hunk.removed.isEmpty, !hunk.inserted.isEmpty,
                       hunk.removed.last?.isWhitespace == false, hunk.inserted.first?.isWhitespace == false {
                        result += AttributedString(" ")
                    }
                    result += Self.insertedPiece(hunk.inserted)
                case .hunk(let hunk):
                    for part in hunk.parts {
                        switch part.kind {
                        case .equal: result += AttributedString(part.text)
                        case .inserted: result += Self.insertedPiece(part.text)
                        case .removed: result += Self.removedPiece(part.text)
                        }
                    }
                }
            }
            // Ränder des Absatzes nicht als Leerraum anzeigen.
            while let first = result.characters.first, first.isNewline {
                result.removeSubrange(result.startIndex..<result.characters.index(after: result.startIndex))
            }
            while let last = result.characters.last, last.isNewline {
                result.removeSubrange(result.characters.index(before: result.endIndex)..<result.endIndex)
            }
            return result
        }

        /// Viele verstreute Änderungen in einem Block?
        static func isScattered(_ hunk: SuggestionReview.Hunk) -> Bool {
            // Mehr als vier geänderte Wortstücke → als Ganzes zeigen (alt durchgestrichen, dann neu).
            hunk.parts.count(where: { $0.kind != .equal }) > 4
        }

        static func insertedPiece(_ text: String) -> AttributedString {
            var piece = AttributedString(text)
            piece.backgroundColor = Paper.inserted
            return piece
        }

        static func removedPiece(_ text: String) -> AttributedString {
            var piece = AttributedString(text)
            piece.strikethroughStyle = Text.LineStyle(pattern: .solid, color: Paper.removed)
            piece.foregroundColor = Paper.removed
            return piece
        }

        /// VoiceOver: Text mit „eingefügt: …“ und „entfernt: …“.
        func spokenDescription(rejected: Set<Int>) -> String {
            var parts: [String] = []
            for run in runs {
                switch run {
                case .text(let text):
                    if let text = text.nonEmpty?.trimmed { parts.append(text) }
                case .hunk(let hunk) where rejected.contains(hunk.id):
                    if let text = hunk.removed.nonEmpty?.trimmed { parts.append(text) }
                    parts.append("(Änderung verworfen)")
                case .hunk(let hunk):
                    if let removed = hunk.removed.nonEmpty?.trimmed { parts.append("entfernt: \(removed)") }
                    if let inserted = hunk.inserted.nonEmpty?.trimmed { parts.append("eingefügt: \(inserted)") }
                }
            }
            return parts.joined(separator: " ")
        }
    }

    /// Zerlegt die Segmente an Leerzeilen in Absätze; Änderungsblöcke bleiben in ihrem Absatz.
    static func paragraphs(of review: SuggestionReview) -> [Paragraph] {
        var result: [Paragraph] = []
        var current = Paragraph(id: 0)
        var nextID = 0
        func startNew() {
            if !current.isBlank { result.append(current) }
            nextID += 1
            current = Paragraph(id: nextID)
        }
        for segment in review.segments {
            switch segment {
            case .equal(let text):
                let pieces = text.components(separatedBy: "\n\n")
                for (index, piece) in pieces.enumerated() {
                    if index > 0 { startNew() }
                    if !piece.isEmpty { current.runs.append(.text(piece)) }
                }
            case .change(let hunk):
                current.runs.append(.hunk(hunk))
            }
        }
        if !current.isBlank { result.append(current) }
        // Unveränderte `# Titel`-Zeile steht schon als Titel über dem Text.
        if let first = result.first, first.hunkIDs.isEmpty, first.headingLevel == 1 {
            result.removeFirst()
        }
        return result
    }
}

/// Dunkle Kapsel über der Claude-Leiste: „Polieren: 3 Änderungen · Alle übernehmen · Verwerfen“.
struct SuggestionDecisionCapsule: View {
    let suggestion: CoAuthorSuggestion
    let rejected: Set<Int>
    let onAccept: () -> Void
    let onReject: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let total = suggestion.review.hunks.count
        let accepted = total - rejected.intersection(Set(suggestion.review.hunks.map(\.id))).count
        let summary = Text("\(suggestion.kind.label): \(total == 1 ? "1 Änderung" : "\(total) Änderungen")")
            .font(.sans(.footnote, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .padding(.leading, 8)
        let buttons = HStack(spacing: 8) {
            Button(action: onReject) {
                Text("Verwerfen")
                    .font(.sans(.footnote))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 44)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            Button(action: onAccept) {
                Text(rejected.isEmpty ? "Alle übernehmen" : "Fertig (\(accepted) von \(total))")
                    .font(.sans(.footnote, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .foregroundStyle(Paper.ink)
                    .background(Paper.ground, in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
        }
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // Große Schrift: Zusammenfassung über den Knöpfen – nebeneinander brachen die Wörter mitten durch.
                VStack(alignment: .leading, spacing: 4) {
                    summary.padding(.top, 8)
                    buttons
                }
                .padding(4)
                .background(Paper.ink, in: .rect(cornerRadius: 26))
            } else {
                HStack(spacing: 8) {
                    summary
                    buttons
                }
                .padding(4)
                .background(Paper.ink, in: .capsule)
            }
        }
        .foregroundStyle(Paper.ground)
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .accessibilityElement(children: .contain)
    }
}
