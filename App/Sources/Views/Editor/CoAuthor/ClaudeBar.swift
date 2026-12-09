import SwiftUI
import KopfstimmeKit

/// Schwebende Steuerleiste unter dem Text: Mikrofon, Ordnen, Weiter, Fragen, Polieren und „Mehr“.
/// Während Claude arbeitet: Fortschritt und Stopp. Liquid Glass – die Leiste ist Steuerung, kein Inhalt.
struct ClaudeBar: View {
    let pipeline: DraftPipeline
    /// Fokus der Aktion zum Zeitpunkt des Tippens (Markierung → Schreibmarke → ganzer Text).
    let focus: () -> CoAuthorTarget
    let hasText: Bool
    let isClaudeAvailable: Bool
    /// Fragen sind im Hintergrund, weil du gerade schreibst – Knopf zum Einblenden.
    let hiddenQuestionCount: Int
    let onDictate: () -> Void
    let onShowQuestions: () -> Void
    let onWriteWhole: () -> Void
    let canWriteWhole: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    private var isCompact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                if pipeline.isRunning {
                    runningBar
                } else {
                    micButton
                    // Schmale Seite (z. B. rechte Falzseite des Duo): erst dichter, dann nur Symbole – nie breiter
                    // als die Seite, sonst schob die Leiste den ganzen Text über den Rand.
                    ViewThatFits(in: .horizontal) {
                        actions(dense: isCompact, labels: true)
                        actions(dense: true, labels: true)
                        actions(dense: true, labels: false)
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: pipeline.isRunning)
        // Wie eine Tab-Leiste: Die Leiste hat eine feste Zone über dem Text (`aiBarHeight`) und wächst nicht mit
        // jeder Schriftgröße – sonst liefen die Beschriftungen ineinander. Große Ansicht per Langdruck.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    // MARK: Teile

    private var micButton: some View {
        Button(action: onDictate) {
            Image(systemName: "mic.fill")
                .font(.sans(.title3, weight: .semibold))
                // „OnAccent“: hell weiß, dunkel schwarz – Weiß auf dem hellen Dunkelmodus-Akzent hätte nur ~2,4:1.
                .foregroundStyle(Color("OnAccent"))
                .frame(width: 30, height: 30)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .tint(Paper.accent)
        .disabled(pipeline.locksText)
        .accessibilityLabel(hasText ? "In den Text sprechen" : "Text einsprechen")
        .help("Sprechen – Claude baut es in deinen Text ein (⌥⌘D)")
    }

    private func actions(dense: Bool, labels: Bool) -> some View {
        let disabled = !isClaudeAvailable || !hasText || pipeline.locksText
        return HStack(spacing: dense ? 0 : 2) {
            HStack(spacing: dense ? 0 : 2) {
            barButton(dense: dense, labels: labels, "Ordnen", systemImage: "text.line.first.and.arrowtriangle.forward",
                      hint: "Reihenfolge, Absätze, Zwischenüberschriften – deine Worte bleiben") {
                pipeline.organize(focus())
            }
            barButton(dense: dense, labels: labels, "Weiter", systemImage: "text.append",
                      hint: "Ein, zwei Absätze an der Schreibmarke weiterschreiben") {
                pipeline.continueWriting(focus())
            }
            barButton(dense: dense, labels: labels, hiddenQuestionCount > 0 ? "Fragen (\(hiddenQuestionCount))" : "Fragen",
                      systemImage: "questionmark.bubble",
                      hint: hiddenQuestionCount > 0 ? "Claudes offene Fragen im Text zeigen"
                                                     : "Claude fragt nach, wo Erleben oder Details fehlen") {
                if hiddenQuestionCount > 0 { onShowQuestions() } else { pipeline.askQuestions(focus()) }
            }
            barButton(dense: dense, labels: labels, "Polieren", systemImage: "sparkles",
                      hint: "Sprache glätten – Inhalt und Stimme bleiben") {
                pipeline.polish(focus())
            }
            }
            .disabled(disabled)
            // Eigenständig gesperrt: „Ganz schreiben“ ist gerade bei leerem Text gefragt.
            moreMenu(dense: dense, labels: labels)
                .disabled(pipeline.locksText || (!canWriteWhole && (!isClaudeAvailable || !hasText)))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .glassEffect(.regular.interactive(), in: .capsule)
        // Steuerleiste wie System-Leisten: wächst nur bis xxxLarge mit (sonst stießen die Beschriftungen
        // aneinander und die Leiste lief aus dem Bild); größer zeigt Langdruck den großen Inhalt.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func barButton(dense: Bool, labels: Bool, _ title: String, systemImage: String, hint: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: systemImage)
                    .font(.sans(.body, weight: .medium))
                    .frame(height: 22)
                if labels {
                    Text(title)
                        .font(.sans(.caption2, weight: .medium))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 2)
            .frame(minWidth: labels ? (dense ? 54 : 62) : 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Paper.ink)
        .accessibilityShowsLargeContentViewer {
            Label(title, systemImage: systemImage)
        }
        .accessibilityLabel(title)
        .accessibilityHint(hint)
        .help(hint)
    }

    private func moreMenu(dense: Bool, labels: Bool) -> some View {
        Menu {
            Button("Ganz schreiben", systemImage: "wand.and.stars", action: onWriteWhole)
                .disabled(!canWriteWhole)
            Section("Umschreiben") {
                ForEach(QuickRewrite.allCases) { kind in
                    Button(kind.label) { pipeline.rewrite(kind, focus: focus()) }
                }
            }
            .disabled(!isClaudeAvailable || !hasText)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: "ellipsis")
                    .font(.sans(.body, weight: .medium))
                    .frame(height: 22)
                if labels { Text("Mehr").font(.sans(.caption2, weight: .medium)) }
            }
            .frame(minWidth: labels ? (dense ? 44 : 52) : 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .foregroundStyle(Paper.ink)
        .accessibilityLabel("Mehr Claude-Aktionen")
    }

    private var runningBar: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(pipeline.progressText.nonEmpty ?? "Claude arbeitet…")
                .font(.sans(.subheadline))
                .lineLimit(1)
                .truncationMode(.tail)
            Button {
                Announcer.stop(pipeline)
            } label: {
                Image(systemName: "stop.fill")
                    .frame(width: 30, height: 30)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stopp")
            .help("Stopp (⌘.)")
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .frame(minHeight: 52)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .combine)
    }
}

/// Kurzer Hinweis über der Leiste (z. B. „Claude hat nichts zu ändern gefunden“).
struct ClaudeNoticeCapsule: View {
    let text: String
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(text).font(.sans(.footnote)).lineLimit(2)
            Button(action: onClose) {
                Image(systemName: "xmark").font(.sans(.caption, weight: .semibold)).frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hinweis schließen")
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .glassEffect(.regular, in: .capsule)
    }
}
