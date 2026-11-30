import SwiftUI
import KopfstimmeKit

/// Schwebende KI-Kapsel unten rechts im Editor. Tippen lässt sie per Glas-Morph in die
/// Umschreib-Aktionen aufgehen; oben wählst du, ob ein Absatz oder der ganze Text gemeint ist.
struct GlassAIButton: View {
    let paragraphs: [String]
    let isBusy: Bool
    /// Ein anderer KI-Schritt läuft (z. B. Metadaten) – Kapsel nicht bedienbar, aber ohne Spinner.
    var isDisabled: Bool = false
    let onRewrite: (QuickRewrite, DraftPipeline.RewriteTarget) -> Void

    @State private var isExpanded = false
    /// `nil` = ganzer Text, sonst der Wortlaut des gewählten Absatzes (Indizes verrutschen beim Tippen).
    /// Gewählter Absatz (Index) – Absätze können gleich lauten, daher nicht über den Text.
    @State private var targetParagraph: Int?
    /// Text des gewählten Absatzes, um die Wahl nach Änderungen am Text nachzuführen.
    @State private var targetText: String?
    @Namespace private var glassNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var morph: Animation? { reduceMotion ? nil : .bouncy }

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            VStack(alignment: .trailing, spacing: 10) {
                if isExpanded {
                    targetMenu
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .glassEffectID("target", in: glassNamespace)

                    ForEach(QuickRewrite.allCases) { kind in
                        Button {
                            onRewrite(kind, target)
                            withAnimation(morph) { isExpanded = false }
                        } label: {
                            Label(kind.label, systemImage: kind.symbol)
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .glassEffectID(kind.id, in: glassNamespace)
                        .accessibilityHint("Schreibt \(targetDescription) um")
                        .help("\(kind.label): \(targetLabel)")
                    }
                }

                Button {
                    withAnimation(morph) { isExpanded.toggle() }
                } label: {
                    Group {
                        if isBusy {
                            ProgressView()
                        } else {
                            Image(systemName: isExpanded ? "xmark" : "sparkles")
                                .font(.title2.weight(.semibold))
                                .contentTransition(.symbolEffect(.replace))
                                .opacity(isDisabled ? 0.4 : 1)
                        }
                    }
                    .frame(width: 56, height: 56)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(isBusy || isDisabled)
                .glassEffect(.regular.tint(Color.accentColor.opacity(0.6)).interactive(), in: .circle)
                .glassEffectID("toggle", in: glassNamespace)
                .accessibilityLabel(isExpanded ? "KI-Aktionen schließen" : "Mit KI umschreiben")
                .accessibilityHint(isDisabled && !isBusy ? "Gerade arbeitet Claude an etwas anderem" : "")
                .help(isExpanded ? "KI-Aktionen schließen (Esc)"
                      : isDisabled && !isBusy ? "Claude arbeitet gerade – kurz warten" : "Mit KI umschreiben")
                // Aufgeklappt schließt Esc das Menü – auch ohne Tastaturfokus auf der Kapsel.
                .keyboardShortcut(isExpanded ? KeyboardShortcut.cancelAction : nil)
            }
        }
        // Esc klappt das Menü wieder zu (Mac, iPad mit Tastatur).
        .onKeyPress(.escape) {
            guard isExpanded else { return .ignored }
            withAnimation(morph) { isExpanded = false }
            return .handled
        }
        #if os(macOS)
        .onExitCommand {
            if isExpanded { withAnimation(morph) { isExpanded = false } }
        }
        #endif
        // Startet ein anderer Schritt, klappt das Menü zu – seine Aktionen wären ohnehin gesperrt.
        .onChange(of: isDisabled) { _, disabled in
            if disabled, isExpanded { withAnimation(morph) { isExpanded = false } }
        }
        .onChange(of: targetParagraph) { _, index in
            targetText = index.flatMap { paragraphs.indices.contains($0) ? paragraphs[$0] : nil }
        }
        .onChange(of: paragraphs) {
            guard let index = targetParagraph, let text = targetText else { return }
            if paragraphs.indices.contains(index), paragraphs[index] == text { return }
            targetParagraph = paragraphs.firstIndex(of: text)
            if targetParagraph == nil { targetText = nil }
        }
    }

    private var target: DraftPipeline.RewriteTarget {
        if let index = targetParagraph, paragraphs.indices.contains(index) {
            return .passage(index: index, text: paragraphs[index])
        }
        return .whole
    }

    private var targetLabel: String {
        guard let index = targetParagraph, paragraphs.indices.contains(index) else { return "Ganzer Text" }
        return "Absatz \(index + 1)"
    }

    /// Für Hinweise: „den ganzen Text“ bzw. „Absatz 2“.
    private var targetDescription: String {
        guard let index = targetParagraph, paragraphs.indices.contains(index) else { return "den ganzen Text" }
        return "Absatz \(index + 1)"
    }

    private var targetMenu: some View {
        Menu {
            Picker("Was soll ich umschreiben?", selection: $targetParagraph) {
                Text("Den ganzen Text").tag(Int?.none)
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { index, paragraph in
                    Text("Absatz \(index + 1): \(String(paragraph.prefix(50)))…").tag(Int?.some(index))
                }
            }
        } label: {
            Label(targetLabel, systemImage: "text.badge.checkmark")
                .font(.subheadline)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel("Ziel der Umschreibung")
        .accessibilityValue(targetLabel)
        .accessibilityHint("Wähl, ob ein Absatz oder der ganze Text umgeschrieben wird")
    }
}
