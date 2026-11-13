import SwiftUI
import KopfstimmeKit

/// Ein Entwurf – die Ansicht folgt der Phase: Briefing → Gliederung → Editor. Inspector für Metadaten.
struct DraftDetailView: View {
    @Bindable var draft: Draft
    @Environment(AppModel.self) private var app
    @State private var showInspector = false

    var body: some View {
        let pipeline = app.pipeline(for: draft)
        content(pipeline)
            .navigationTitle(draft.displayTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    phaseMenu
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showInspector.toggle()
                    } label: {
                        Label("Details", systemImage: "sidebar.trailing")
                    }
                    .accessibilityLabel(showInspector ? "Details ausblenden" : "Details einblenden")
                }
            }
            .inspector(isPresented: $showInspector) {
                InspectorView(draft: draft, pipeline: pipeline)
                    .inspectorColumnWidth(min: 300, ideal: 340, max: 460)
                    #if os(iOS)
                    .presentationDetents([.medium, .large])
                    #endif
            }
            .alert("Hoppla", isPresented: Binding(
                get: { pipeline.errorMessage != nil },
                set: { if !$0 { pipeline.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(pipeline.errorMessage ?? "")
            }
            .focusedSceneValue(\.draftActions, DraftActions(
                canPush: !pipeline.isRunning && app.wordpress != nil
                    && draft.markdown.nonEmpty != nil && !draft.phase.isLiveOrScheduled,
                push: { pipeline.pushDraft() }
            ))
            .onChange(of: draft.markdown) {
                draft.updatedAt = .now
            }
            .onChange(of: pipeline.step) { oldStep, newStep in
                // Nach dem Schreiben die Details zeigen – Titel & Tags sind jetzt da.
                if oldStep == .metadata, newStep == .idle, draft.phase == .editing { showInspector = true }
            }
    }

    @ViewBuilder
    private func content(_ pipeline: DraftPipeline) -> some View {
        switch draft.phase {
        case .idea, .briefing:
            // Eine Idee öffnet direkt im Briefing – sobald Claude gliedert, wird sie zum Entwurf.
            BriefingView(draft: draft, pipeline: pipeline)
        case .outline:
            OutlineEditorView(draft: draft, pipeline: pipeline)
        case .writing, .editing, .inWordPress, .scheduled, .published:
            EditorView(draft: draft, pipeline: pipeline)
        }
    }

    /// Zurückspringen zu früheren Schritten, ohne etwas zu verlieren.
    private var phaseMenu: some View {
        Menu {
            Button("Briefing", systemImage: Phase.briefing.symbol) { draft.phase = .briefing }
            Button("Gliederung", systemImage: Phase.outline.symbol) { draft.phase = .outline }
                .disabled(draft.outline == nil)
            Button("Text", systemImage: Phase.editing.symbol) {
                draft.phase = draft.wpPostID == nil ? .editing : .inWordPress
            }
            .disabled(draft.markdown.nonEmpty == nil || draft.phase.hasText)
        } label: {
            Label("Schritt", systemImage: draft.phase.symbol)
        }
        .disabled(app.pipeline(for: draft).isRunning || draft.phase.isLiveOrScheduled)
        .accessibilityLabel("Schritt wechseln, aktuell \(draft.phase.label)")
    }
}
