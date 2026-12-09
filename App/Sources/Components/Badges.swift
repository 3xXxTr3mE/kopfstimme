import SwiftUI
import KopfstimmeKit

extension Phase {
    var tint: Color {
        switch self {
        case .idea: .mint
        case .briefing: .orange
        case .outline: .teal
        case .writing: .purple
        case .editing: .indigo
        case .inWordPress: .blue
        case .scheduled: .pink
        case .published: .green
        }
    }
}

/// Kleine Kapsel mit der Phase eines Entwurfs.
struct PhaseBadge: View {
    let phase: Phase
    /// In einer ausgewählten Mac-Listenzeile (Akzentfläche) wären Phasenfarbe und Primärtext unsichtbar.
    @Environment(\.backgroundProminence) private var backgroundProminence

    var body: some View {
        let onAccent = backgroundProminence == .increased
        // Text in Primärfarbe (Kontrast ≥ 4.5:1), die Phasenfarbe tragen Symbol und Hintergrund.
        // Bewusst HStack statt Label: In Listenzeilen reserviert iOS für Label-Symbole die breite
        // Symbolspalte der Liste – dann klafft eine Lücke und der Text bricht um („In / WordPress“).
        HStack(spacing: 4) {
            Image(systemName: phase.symbol)
                .foregroundStyle(onAccent ? Color.white : phase.tint)
            Text(phase.label)
                .foregroundStyle(onAccent ? Color.white : Color.primary)
        }
            .font(.sans(.caption2, weight: .semibold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(onAccent ? Color.white.opacity(0.2) : phase.tint.opacity(0.14), in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Phase: \(phase.label)")
    }
}

/// Fehler- bzw. Erfolgsmeldung: Text in Primärfarbe (gut lesbar), nur das Symbol ist farbig.
struct StatusLabel: View {
    enum Kind {
        case error, success

        var symbol: String {
            switch self {
            case .error: "exclamationmark.triangle.fill"
            case .success: "checkmark.circle.fill"
            }
        }

        var tint: Color {
            switch self {
            case .error: .red
            case .success: .green
            }
        }

        var spokenPrefix: String {
            switch self {
            case .error: "Fehler"
            case .success: "Erledigt"
            }
        }
    }

    let text: String
    var kind: Kind = .error

    init(_ text: String, kind: Kind = .error) {
        self.text = text
        self.kind = kind
    }

    var body: some View {
        Label {
            Text(text)
                .foregroundStyle(.primary)
        } icon: {
            Image(systemName: kind.symbol)
                .foregroundStyle(kind.tint)
        }
        .font(.sans(.footnote))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(kind.spokenPrefix): \(text)")
    }
}

/// Warnung, wenn SwiftData nicht wie gewohnt per iCloud speichert (nur lokal bzw. gar nicht).
struct StorageBanner: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let text = app.storageMode.bannerText {
            Label {
                Text(text)
                    .foregroundStyle(.primary)
            } icon: {
                Image(systemName: app.storageMode == .memoryOnly ? "exclamationmark.triangle.fill" : "icloud.slash")
                    .foregroundStyle(app.storageMode == .memoryOnly ? Color.red : Color.orange)
            }
            .font(.sans(.footnote))
            .accessibilityElement(children: .combine)
        }
    }
}

/// Stil-Check-Bewertungen als kleine Chips mit fünf Punkten.
struct ScoreChips: View {
    let scores: [String: Int]

    private static let names: [String: String] = [
        "stimme": "Stimme", "emotion": "Emotion", "struktur": "Struktur",
        "fakten": "Fakten", "lesefluss": "Lesefluss"
    ]

    private struct Item: Identifiable {
        let key: String
        let value: Int
        var id: String { key }
    }

    private var ordered: [Item] {
        let known = Critique.dimensions.compactMap { key in scores[key].map { Item(key: key, value: $0) } }
        let rest = scores.keys
            .filter { !Critique.dimensions.contains($0) }
            .sorted()
            .map { Item(key: $0, value: scores[$0] ?? 0) }
        return known + rest
    }

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(ordered) { item in
                chip(name: Self.names[item.key] ?? item.key.capitalized, score: item.value)
            }
        }
    }

    private func chip(name: String, score: Int) -> some View {
        HStack(spacing: 6) {
            Text(name).font(.sans(.caption, weight: .medium))
            HStack(spacing: 2) {
                ForEach(1...5, id: \.self) { index in
                    Circle()
                        .fill(index <= score ? color(for: score) : Color.secondary.opacity(0.25))
                        .frame(width: 6, height: 6)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color(for: score).opacity(0.12), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(score) von 5")
    }

    private func color(for score: Int) -> Color {
        switch score {
        case ..<3: .orange
        case 3: .yellow
        default: .green
        }
    }
}

/// Einfaches Fließ-Layout für Chips (bricht in die nächste Zeile um).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        for row in rows {
            var x = bounds.minX
            for index in row.indices {
                let size = Self.size(of: subviews[index], maxWidth: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = Self.size(of: subviews[index], maxWidth: maxWidth)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > maxWidth, !current.indices.isEmpty {
                let nextY = current.y + current.height + spacing
                rows.append(current)
                current = Row(y: nextY)
                current.indices = [index]
                current.width = size.width
                current.height = size.height
            } else {
                current.indices.append(index)
                current.width = needed
                current.height = max(current.height, size.height)
            }
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }

    /// Wunschgröße – ist ein Element allein breiter als die Zeile (große Schrift, schmaler Rand), bekommt es die
    /// Zeilenbreite und bricht um, statt über den Rand hinauszulaufen.
    private static func size(of subview: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard maxWidth.isFinite, ideal.width > maxWidth else { return ideal }
        return subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
    }
}
