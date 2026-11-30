import SwiftUI
import KopfstimmeKit

/// Schritt 1 „Kopf ausleeren“: Gedanken einkippen (tippen, sprechen, Links, Fotos), Claude sortiert sie zu einem
/// Briefing, stellt kurze Rückfragen – und schreibt auf einen Tipp los. Das klassische Briefing-Formular steht
/// eingeklappt unter „Details“.
struct BriefingView: View {
    @Bindable var draft: Draft
    let pipeline: DraftPipeline
    /// „Los, schreib!“ – der Aufrufer fragt nach, falls schon Text da ist.
    var onWrite: () -> Void = {}
    @Environment(AppModel.self) private var app
    @FocusState private var thoughtsFocused: Bool
    /// Je Gerät gemerkt: Wer die Felder lieber selbst ausfüllt, hat sie gleich offen.
    @AppStorage("briefingDetailsExpanded") private var detailsExpanded = false
    #if os(iOS)
    @State private var showSettings = false
    #endif

    var body: some View {
        Form {
            ThoughtDumpSection(draft: draft, pipeline: pipeline, canUseClaude: hasClaude, isFocused: $thoughtsFocused)

            if let extraction = draft.extraction {
                ExtractionSummary(draft: draft, extraction: extraction, detailsExpanded: $detailsExpanded)
            }

            if !draft.openQuestions.isEmpty {
                FollowUpQuestionsSection(draft: draft)
            }

            MaterialSection(draft: draft)

            BriefingDetailsSections(draft: draft, isExpanded: $detailsExpanded)
        }
        .formStyle(.grouped)
        // Platz unter dem letzten Abschnitt, damit nichts hinter der Aktionsleiste endet.
        .contentMargins(.bottom, 16, for: .scrollContent)
        .scrollEdgeEffectStyle(.hard, for: .bottom)
        .safeAreaBar(edge: .bottom) {
            actionBar
        }
        // Neuer, leerer Entwurf (⌘N, „Neuer Post“): gleich lostippen können.
        .task(id: draft.id) {
            guard draft.isUntouchedEmpty else { return }
            // Ein Lauf später – sonst gewinnt die Liste den Fokus, die gerade die Auswahl gesetzt hat.
            try? await Task.sleep(for: .milliseconds(150))
            thoughtsFocused = true
        }
        #if os(iOS)
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fertig") { showSettings = false }
                        }
                    }
            }
        }
        #endif
    }

    // MARK: Aktionsleiste

    /// Claude-Key vorhanden? Im Demo-Modus mit `-demoClaude YES` so tun, als ob – nur für Screenshots der Leiste.
    private var hasClaude: Bool {
        if app.claude != nil { return true }
        #if DEBUG
        return DemoData.isActive && UserDefaults.standard.bool(forKey: "demoClaude")
        #else
        return false
        #endif
    }

    private var hasMaterial: Bool {
        draft.effectiveThoughts.nonEmpty != nil || draft.topic.nonEmpty != nil
    }

    @ViewBuilder
    private var actionBar: some View {
        Group {
            if pipeline.isRunning {
                StreamingIndicator(text: pipeline.progressText) { Announcer.stop(pipeline) }
            } else if !hasClaude {
                claudeKeyButton
            } else {
                // Schmal (iPhone): „Erst Gliederung“ nur als Symbol, damit nichts umbricht.
                ViewThatFits(in: .horizontal) {
                    writeButtons(compactSecondary: false)
                    writeButtons(compactSecondary: true)
                }
            }
        }
        .controlSize(.large)
        .padding(.horizontal)
        .padding(.bottom, 12)
    }

    private func writeButtons(compactSecondary: Bool) -> some View {
        HStack(spacing: 10) {
            Button(action: onWrite) {
                Label("Los, schreib!", systemImage: "sparkles")
                    .lineLimit(1)
                    .frame(minWidth: 140, maxWidth: 240)
            }
            .buttonStyle(.glassProminent)
            .disabled(!hasMaterial)
            .help(pipeline.needsSortingBeforeWriting
                  ? "Sortiert deine Gedanken, gliedert und schreibt in einem Rutsch (⌘↩)"
                  : "Gliedert und schreibt den Text in einem Rutsch (⌘↩)")

            // Sekundär daneben und nur mit Thema – ohne wäre es ein toter grauer Knopf. „Sortieren“ steht im
            // Hinweis unter den Gedanken und im Menü „Post“ (⇧⌘K).
            if draft.topic.nonEmpty != nil {
                Button {
                    pipeline.makeOutline()
                } label: {
                    if compactSecondary {
                        Label("Erst Gliederung", systemImage: "list.bullet.indent")
                            .labelStyle(.iconOnly)
                    } else {
                        Label("Erst Gliederung", systemImage: "list.bullet.indent")
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Erst Gliederung")
                .help("Erst die Gliederung vorschlagen und prüfen (⌥⌘↩)")
            }
        }
    }

    /// Ohne Claude-Key: ein aktiver Weg zum Key statt eines toten grauen Knopfs.
    @ViewBuilder
    private var claudeKeyButton: some View {
        #if os(macOS)
        SettingsLink {
            Label("Claude-Key eintragen…", systemImage: "key")
                .frame(maxWidth: 260)
        }
        .buttonStyle(.glassProminent)
        .help("Einstellungen öffnen – ohne Claude-Key kann ich nicht schreiben")
        #else
        Button {
            showSettings = true
        } label: {
            Label("Claude-Key eintragen…", systemImage: "key")
                .frame(maxWidth: 260)
        }
        .buttonStyle(.glassProminent)
        .accessibilityHint("Öffnet die Einstellungen – ohne Claude-Key kann ich nicht schreiben")
        #endif
    }
}
