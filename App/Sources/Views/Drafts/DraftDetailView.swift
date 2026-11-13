import SwiftUI
import KopfstimmeKit

/// Ein Entwurf – die Ansicht folgt der Phase: Briefing → Gliederung → Editor. Inspector für Metadaten.
struct DraftDetailView: View {
    @Bindable var draft: Draft
    @Environment(AppModel.self) private var app
    @State private var showInspector = DemoData.showsInspector
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @State private var touchTask: Task<Void, Never>?

    /// Auf dem iPhone wird der Inspector zum Sheet – dort braucht er einen „Fertig“-Knopf.
    @ViewBuilder
    private func inspectorContent(_ pipeline: DraftPipeline) -> some View {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            // Eigene Kopfzeile statt NavigationStack: Im Inspector-Sheet blendet iOS dessen Leiste aus.
            InspectorView(draft: draft, pipeline: pipeline)
                .safeAreaInset(edge: .top, spacing: 0) {
                    HStack {
                        Text("Details")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button("Fertig") { showInspector = false }
                            .buttonStyle(.glassProminent)
                            .tint(.accentColor)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 8)
                }
        } else {
            InspectorView(draft: draft, pipeline: pipeline)
        }
        #else
        InspectorView(draft: draft, pipeline: pipeline)
        #endif
    }

    var body: some View {
        let pipeline = app.pipeline(for: draft)
        content(pipeline)
            .navigationTitle(draft.displayTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    exportMenu
                }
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
                inspectorContent(pipeline)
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
                push: { pipeline.pushDraft() },
                canStop: pipeline.isRunning,
                stop: { Announcer.stop(pipeline) },
                isInspectorShown: showInspector,
                toggleInspector: { showInspector.toggle() }
            ))
            // VoiceOver: Beginn, Schrittwechsel, Ende und „Neue Fassung – Rückgängig möglich“ ansagen.
            .announcesProgress(of: pipeline)
            .onChange(of: draft.markdown) {
                // Entprellt: nicht bei jedem Tastendruck/Stream-Häppchen alle Listen neu sortieren.
                touchTask?.cancel()
                touchTask = Task {
                    guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
                    touch()
                }
            }
            .onDisappear {
                guard let pending = touchTask else { return }
                pending.cancel()
                touch()
            }
            .onChange(of: pipeline.step) { oldStep, newStep in
                // Nach dem Schreiben die Details zeigen – Titel & Tags sind jetzt da.
                if oldStep == .metadata, newStep == .idle, draft.phase == .editing { showInspector = true }
            }
    }

    private func touch() {
        touchTask = nil
        guard draft.modelContext != nil, !draft.isDeleted else { return }
        draft.updatedAt = .now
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

    /// Teilen/Exportieren: Markdown, eigenständiges HTML oder Gutenberg-HTML für die Zwischenablage.
    private var exportMenu: some View {
        Menu {
            ShareLink(item: DraftExportItem(draft: draft, format: .markdown),
                      preview: SharePreview(draft.displayTitle)) {
                Label("Als Markdown teilen", systemImage: "doc.plaintext")
            }
            ShareLink(item: DraftExportItem(draft: draft, format: .html),
                      preview: SharePreview(draft.displayTitle)) {
                Label("Als HTML teilen", systemImage: "doc.richtext")
            }
            Button("Gutenberg-HTML kopieren", systemImage: "doc.on.clipboard") {
                DraftExport.copyGutenberg(for: draft)
                Announcer.announce("Gutenberg-HTML kopiert")
            }
        } label: {
            Label("Teilen", systemImage: "square.and.arrow.up")
        }
        .disabled(draft.markdown.nonEmpty == nil)
        .accessibilityLabel("Teilen oder exportieren")
        .accessibilityHint(draft.markdown.nonEmpty == nil ? "Geht, sobald der Text steht." : "")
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
