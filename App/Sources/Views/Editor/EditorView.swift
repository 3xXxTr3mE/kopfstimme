import SwiftUI
import KopfstimmeKit

/// Der Schreibtisch: Text bearbeiten oder Vorschau ansehen, schwebende KI-Kapsel zum Umschreiben.
/// iPhone Duo: Teilt der Falz den Editor, stehen Text und Live-Vorschau auf je einer Seite – wie ein
/// aufgeschlagenes Buch (senkrechter Falz) bzw. Vorschau oben, Text unten (waagerechter Falz).
struct EditorView: View {
    @Bindable var draft: Draft
    let pipeline: DraftPipeline

    enum Mode: String, CaseIterable, Identifiable {
        case text = "Text"
        case preview = "Vorschau"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .text
    @Environment(\.displayFold) private var fold
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frame: CGRect = .zero

    /// Mindestgröße jeder Falzseite, damit Text und Vorschau nebeneinander lesbar bleiben.
    private static let minimumPane: CGFloat = 300

    /// Der Falz teilt den Editor – dann gibt es keinen Umschalter, beide Seiten sind sichtbar.
    private var isFoldSplit: Bool {
        fold?.split(of: frame, minimum: Self.minimumPane) != nil
    }

    var body: some View {
        FoldSplitPanes(minimum: Self.minimumPane) {
            // Vorschau links bzw. oben (aus der Distanz lesbar), Text rechts bzw. unten an der Tastatur.
            LivePreview(draft: draft)
        } second: {
            textPane
        } single: {
            switch mode {
            case .text: textPane
            case .preview: LivePreview(draft: draft)
            }
        }
        .background {
            Color.clear.onGlobalFrameChange($frame, tracksVerticalPosition: true)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            statusBar
        }
        .focusedSceneValue(\.editorModeActions, isFoldSplit ? nil : EditorModeActions(
            isPreview: mode == .preview,
            toggle: { mode = mode == .text ? .preview : .text }
        ))
        .toolbar {
            if !isFoldSplit {
                ToolbarItem(placement: .principal) {
                    Picker("Ansicht", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                // Der Picker bringt sein eigenes Glas mit – sonst doppelter Rand.
                .sharedBackgroundVisibility(.hidden)
            }
        }
    }

    /// Text (live oder bearbeitbar) mit schwebender KI-Kapsel.
    private var textPane: some View {
        ZStack(alignment: .bottomTrailing) {
            if pipeline.isWriting {
                streamingText
            } else {
                editor
            }

            if !pipeline.isWriting, draft.markdown.nonEmpty != nil {
                GlassAIButton(paragraphs: MarkdownTools.paragraphs(in: draft.markdown),
                              isBusy: pipeline.locksText) { kind, target in
                    pipeline.rewrite(kind, target: target)
                }
                .padding(20)
            }
        }
    }

    /// Bearbeitbarer Text – angenehme Zeilenhöhe, Lesebreite max. ~720 pt.
    /// Während Stil-Check/Umschreiben gesperrt, damit deine Änderungen nicht überschrieben werden.
    private var editor: some View {
        TextEditor(text: $draft.markdown)
            // Label direkt am Editor – nicht am Container samt Sperr-Hinweis.
            .accessibilityLabel("Text des Blogposts")
            .font(.body)
            .lineSpacing(6)
            .scrollContentBackground(.hidden)
            // Platz unter der letzten Zeile: Sie lässt sich über die KI-Kapsel und „Neuer Gedanke“ hinausscrollen.
            .contentMargins(.bottom, 96, for: .scrollContent)
            .frame(maxWidth: 720)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .disabled(pipeline.locksText)
            .opacity(pipeline.locksText ? 0.6 : 1)
            .overlay {
                if pipeline.locksText {
                    Label("Claude überarbeitet gerade den Text – kurz warten", systemImage: "lock")
                        .font(.footnote.weight(.medium))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.regularMaterial, in: .capsule)
                        .padding()
                }
            }
            .animation(reduceMotion ? nil : .snappy, value: pipeline.locksText)
    }

    /// Während Claude schreibt: Live-Text, scrollt automatisch mit.
    private var streamingText: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(draft.markdown.isEmpty ? "…" : draft.markdown)
                        .font(.body)
                        .lineSpacing(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: 720)
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 96)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: draft.markdown) {
                proxy.scrollTo("end", anchor: .bottom)
            }
        }
    }

    @ViewBuilder
    private var statusBar: some View {
        VStack(spacing: 8) {
            if pipeline.isRunning {
                StreamingIndicator(text: pipeline.progressText) { Announcer.stop(pipeline) }
            } else if pipeline.undoMarkdown != nil {
                HStack(spacing: 8) {
                    Label("Neue Fassung übernommen", systemImage: "wand.and.sparkles")
                        .font(.footnote)
                    Button {
                        withAnimation(reduceMotion ? nil : .default) { pipeline.undo() }
                    } label: {
                        Text("Rückgängig")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHint("Stellt die vorherige Fassung wieder her")
                }
                .padding(.leading, 14)
                .padding(.trailing, 4)
                .glassEffect(.regular, in: .capsule)
            }
        }
        .padding(.top, 6)
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : .snappy, value: pipeline.isRunning)
    }
}

/// Vorschau, die beim Tippen kurz wartet, statt bei jedem Zeichen das HTML samt Fotos neu zu bauen.
private struct LivePreview: View {
    let draft: Draft
    @State private var html: String?

    private struct Key: Equatable {
        var title: String
        var markdown: String
        var attachments: Int
    }

    var body: some View {
        Group {
            if let html {
                PreviewView(html: html)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: Key(title: draft.displayTitle, markdown: draft.markdown, attachments: draft.attachments?.count ?? 0)) {
            if html != nil {
                guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            }
            html = PreviewHTML.make(for: draft)
        }
    }
}
