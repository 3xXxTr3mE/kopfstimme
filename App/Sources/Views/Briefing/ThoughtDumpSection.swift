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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Zeilenhöhe des Felds, aus der tatsächlichen Schrift (Alegreya, mit Dynamic Type skaliert) statt einer festen
    /// Zahl – die Höchsthöhe des Felds ist ein Vielfaches davon, damit unten keine Zeile halb angeschnitten stehen bleibt.
    private var lineHeight: CGFloat {
        Hausschrift.serifLineHeight(.body, dynamicTypeSize: dynamicTypeSize)
    }

    static let placeholder = "Was geht dir durch den Kopf? Tipp, sprich, füg Links ein – unsortiert ist okay."

    /// Zeigt bei alten Entwürfen die Vorbelegung (Notizen bzw. Thema), übernimmt sie aber erst beim ersten
    /// Bearbeiten ins Modell – bloßes Öffnen schreibt nichts (sonst ein iCloud-Schreibvorgang je Gerät und Blick).
    /// Nach dem Bearbeiten nur noch `thoughts`, sonst spränge die Vorbelegung nach dem Leeren wieder hinein.
    private var thoughts: Binding<String> {
        Binding(get: { editedHere || draft.thoughts.nonEmpty != nil ? draft.thoughts : draft.thoughtsSeed },
                set: { text in
                    draft.adoptThoughtsSeedIfNeeded()
                    draft.setThoughts(text)
                    editedHere = true
                })
    }

    /// In dieser Ansicht schon bearbeitet (dann gilt nur noch `thoughts`).
    @State private var editedHere = false

    /// Mindesthöhe: ganze Zeilen plus Innenabstand – so steht auch hier keine halbe Zeile.
    private var editorHeight: CGFloat {
        #if os(macOS)
        let lines: CGFloat = 11
        #else
        let lines: CGFloat = dynamicTypeSize.isAccessibilitySize ? 4 : 7
        #endif
        return (lines * lineHeight).rounded() + 16
    }

    var body: some View {
        Section {
            ZStack(alignment: .topLeading) {
                // Deine Gedanken sind dein Text → Serife (Bedienung und Claude stehen in Alegreya Sans).
                TextEditor(text: thoughts)
                    .font(Paper.body())
                    .scrollContentBackground(.hidden)
                    .focused(isFocused)
                    .frame(minHeight: editorHeight, maxHeight: editorMaxHeight)
                    .autohidingTextEditorScrollers()
                    // Weicher Auslauf unten: Scrollt das Feld, steht dort keine halb abgeschnittene Zeile.
                    .mask {
                        VStack(spacing: 0) {
                            Color.black
                            LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                                .frame(height: 14)
                        }
                    }
                    .accessibilityLabel("Kopf ausleeren")
                    .accessibilityHint("Gedanken, Stichpunkte und Links – gern unsortiert")
                if thoughts.wrappedValue.isEmpty {
                    Text(Self.placeholder)
                        .font(Paper.body())
                        .foregroundStyle(.tertiary)
                        .padding(placeholderInsets)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }

            // Bei Bedienungshilfe-Größen untereinander – nebeneinander trennte „Einsprechen“ mitten im Wort.
            let voiceLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 12))
            voiceLayout {
                VoiceCaptureButton(title: "Einsprechen") { text in
                    draft.appendThoughts(text)
                    draft.updatedAt = .now
                }
                .lineLimit(1)
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                if let words = wordCount {
                    Text(words)
                        .font(.sans(.footnote).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if canUseClaude, draft.hasUnsortedThoughts, !pipeline.isRunning, pipeline.isInBriefingStage {
                unsortedHint
            }
        } header: {
            Text("Gedanken")
        }
        .onChange(of: draft.id) { editedHere = false }
    }

    /// Lange Diktate scrollen im Feld, statt Zusammenfassung und Rückfragen weit nach unten zu schieben.
    private var editorMaxHeight: CGFloat {
        #if os(macOS)
        let lines: CGFloat = 18
        #else
        let lines: CGFloat = dynamicTypeSize.isAccessibilitySize ? 8 : 12
        #endif
        // Ganze Zeilen plus Innenabstand des TextEditors (oben/unten).
        return (lines * lineHeight).rounded() + 16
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
    @ViewBuilder
    private var unsortedHint: some View {
        let text = Text(draft.extraction == nil
                        ? "Soll ich das erst sortieren und kurz nachfragen? „Ganz schreiben“ geht auch direkt."
                        : "Da ist Neues dazugekommen, das noch nicht in den Angaben steht.")
            .font(.sans(.callout))
            .fixedSize(horizontal: false, vertical: true)
        let button = Button("Sortieren") { pipeline.sortThoughts() }
            .buttonStyle(.hausschriftBordered)
            .lineLimit(1)
            .help("Gedanken neu in die Angaben sortieren (⇧⌘K)")
        if dynamicTypeSize.isAccessibilitySize {
            // Große Schrift: Knopf unter den Text, sonst wird beides zu schmal.
            VStack(alignment: .leading, spacing: 10) {
                text
                button
            }
        } else {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "sparkles")
                    .foregroundStyle(Paper.accent)
                    .accessibilityHidden(true)
                text.frame(maxWidth: .infinity, alignment: .leading)
                button
            }
        }
    }
}
