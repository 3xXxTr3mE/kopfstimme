import SwiftUI
import KopfstimmeKit

/// Der Schreibtisch: Text bearbeiten oder Vorschau ansehen, schwebende KI-Kapsel zum Umschreiben.
struct EditorView: View {
    @Bindable var draft: Draft
    let pipeline: DraftPipeline

    enum Mode: String, CaseIterable, Identifiable {
        case text = "Text"
        case preview = "Vorschau"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .text

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            switch mode {
            case .text:
                if pipeline.isWriting {
                    streamingText
                } else {
                    editor
                }
            case .preview:
                PreviewView(html: PreviewHTML.make(for: draft))
            }

            if mode == .text, !pipeline.isWriting, draft.markdown.nonEmpty != nil {
                GlassAIButton(paragraphs: MarkdownTools.paragraphs(in: draft.markdown),
                              isBusy: pipeline.locksText) { kind, target in
                    pipeline.rewrite(kind, target: target)
                }
                .padding(20)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            statusBar
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Ansicht", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
    }

    /// Bearbeitbarer Text – angenehme Zeilenhöhe, Lesebreite max. ~720 pt.
    /// Während Stil-Check/Umschreiben gesperrt, damit deine Änderungen nicht überschrieben werden.
    private var editor: some View {
        TextEditor(text: $draft.markdown)
            .font(.body)
            .lineSpacing(6)
            .scrollContentBackground(.hidden)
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
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            .animation(.snappy, value: pipeline.locksText)
            .accessibilityLabel("Text des Blogposts")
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
                .padding(.vertical, 12)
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
                StreamingIndicator(text: pipeline.progressText) { pipeline.cancel() }
            } else if pipeline.undoMarkdown != nil {
                HStack(spacing: 12) {
                    Label("Neue Fassung übernommen", systemImage: "wand.and.sparkles")
                        .font(.footnote)
                    Button("Rückgängig") {
                        withAnimation { pipeline.undo() }
                    }
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassEffect(.regular, in: .capsule)
            }
        }
        .padding(.top, 6)
        .frame(maxWidth: .infinity)
        .animation(.snappy, value: pipeline.isRunning)
    }
}
