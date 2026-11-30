import SwiftUI
import KopfstimmeKit

/// „Kopf ausleeren“: ein großes, ruhiges Feld für alles, was dir durch den Kopf geht – dazu Einsprechen und
/// der Hinweis, wenn neue Gedanken noch nicht ins Briefing sortiert sind.
struct ThoughtDumpSection: View {
    @Bindable var draft: Draft
    let pipeline: DraftPipeline
    /// Ohne Claude-Key gibt's nichts zu sortieren – dann kein Hinweis (die Leiste führt zum Key).
    var canUseClaude: Bool
    var isFocused: FocusState<Bool>.Binding

    static let placeholder = "Was geht dir durch den Kopf? Tipp, sprich, füg Links ein – unsortiert ist okay."

    /// Nur `thoughts` – die Vorbelegung alter Entwürfe übernimmt `adoptThoughtsSeedIfNeeded()` einmalig beim
    /// Erscheinen. Sonst spränge sie nach dem Leeren des Felds wieder hinein.
    private var thoughts: Binding<String> {
        Binding(get: { draft.thoughts },
                set: { draft.setThoughts($0) })
    }

    private var editorHeight: CGFloat {
        #if os(macOS)
        220
        #else
        170
        #endif
    }

    var body: some View {
        Section {
            ZStack(alignment: .topLeading) {
                TextEditor(text: thoughts)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .focused(isFocused)
                    .frame(minHeight: editorHeight, maxHeight: editorMaxHeight)
                    .accessibilityLabel("Kopf ausleeren")
                    .accessibilityHint("Gedanken, Stichpunkte und Links – gern unsortiert")
                if draft.thoughts.isEmpty {
                    Text(Self.placeholder)
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .padding(placeholderInsets)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }

            HStack(spacing: 12) {
                VoiceCaptureButton(title: "Einsprechen") { text in
                    draft.appendThoughts(text)
                    draft.updatedAt = .now
                }
                Spacer(minLength: 0)
                if let words = wordCount {
                    Text(words)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if canUseClaude, draft.hasUnsortedThoughts, !pipeline.isRunning {
                unsortedHint
            }
        } header: {
            Text("Kopf ausleeren")
        }
        .onAppear { draft.adoptThoughtsSeedIfNeeded() }
        .onChange(of: draft.id) { draft.adoptThoughtsSeedIfNeeded() }
    }

    /// Lange Diktate scrollen im Feld, statt Zusammenfassung und Rückfragen weit nach unten zu schieben.
    private var editorMaxHeight: CGFloat {
        #if os(macOS)
        420
        #else
        300
        #endif
    }

    private var placeholderInsets: EdgeInsets {
        #if os(macOS)
        EdgeInsets(top: 0, leading: 5, bottom: 0, trailing: 5)
        #else
        EdgeInsets(top: 8, leading: 5, bottom: 0, trailing: 5)
        #endif
    }

    private var wordCount: String? {
        let count = draft.thoughts.split(whereSeparator: \.isWhitespace).count
        guard count > 0 else { return nil }
        return count == 1 ? "1 Wort" : "\(count) Wörter"
    }

    /// Neue Gedanken seit dem letzten Sortieren.
    private var unsortedHint: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(draft.extraction == nil
                 ? "Soll ich das erst sortieren und kurz nachfragen? „Los, schreib!“ geht auch direkt."
                 : "Da ist Neues dazugekommen, das noch nicht im Briefing steht.")
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Sortieren") { pipeline.sortThoughts() }
                .buttonStyle(.bordered)
                .help("Gedanken neu ins Briefing sortieren (⇧⌘K)")
        }
    }
}
