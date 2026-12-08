import SwiftUI
import SwiftData
import KopfstimmeKit

/// Ein Entwurf – die Ansicht folgt der Phase: Briefing → Gliederung → Editor. Inspector für Metadaten.
struct DraftDetailView: View {
    @Bindable var draft: Draft
    @Environment(AppModel.self) private var app
    @Environment(RootSelection.self) private var rootSelection
    /// iPhone Duo aufgeklappt: Die Details stehen auf der anderen Falzseite statt in einer eigenen Spalte.
    @Environment(\.showsInspectorBesideDraft) private var inspectorBeside
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @State private var touchTask: Task<Void, Never>?
    /// „Los, schreib!“, obwohl schon Text da ist – erst nachfragen.
    @State private var confirmsRewrite = false
    /// Was „Neu schreiben“ im Bestätigungsdialog startet: aus dem Briefing (Los, schreib!) oder aus der Gliederung.
    @State private var rewritesFromOutline = false
    /// Social-Teaser (Mastodon, Bluesky, Instagram, Newsletter) als Blatt.
    @State private var showsSocialTeasers = false
    /// Versionsverlauf (lokal, siehe `DraftHistoryStore`).
    @State private var showHistory = false
    /// „Als Vorlage speichern“ offen.
    @State private var savesAsTemplate = false

    /// Details offen – gemeinsam mit der Wurzel, damit sie das Auf- und Zuklappen des Duo überstehen.
    private var showInspector: Bool {
        get { rootSelection.showsInspector }
        nonmutating set { rootSelection.showsInspector = newValue }
    }

    /// Kompakte Breite: Die Wurzel zeigt die Details als Sheet (`CompactInspectorSheet`) – ein Sheet dieser
    /// Ansicht bliebe beim Aufklappen des Duo als leerer Geist stehen, weil die Ansicht mitten darin verschwindet.
    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    var body: some View {
        let pipeline = app.pipeline(for: draft)
        content(pipeline)
            .navigationTitle(draft.listTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            // iPhone: Im Entwurf keine Tab-Leiste samt „Neuer Gedanke“ – sonst stapeln sich unten bis zu drei
            // schwebende Ebenen über dem Text (Tab-Leiste, Zubehör, Hauptknopf des Schritts).
            .toolbarVisibility(isCompact ? .hidden : .automatic, for: .tabBar)
            #endif
            .toolbar {
                // Teilen erst, wenn es Text gibt – ein ausgegrauter Knopf ohne Erklärung hilft niemandem.
                if draft.markdown.nonEmpty != nil {
                    ToolbarItem(placement: .primaryAction) {
                        exportMenu
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    phaseMenu
                }
                #if os(macOS)
                ToolbarItem(placement: .secondaryAction) {
                    Button("Verlauf", systemImage: "clock.arrow.circlepath") { showHistory = true }
                        .help("Frühere Fassungen vergleichen und wiederherstellen")
                        .disabled(draft.markdown.nonEmpty == nil && !DraftHistoryStore.shared.hasVersions(for: draft.id))
                }
                #endif
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showInspector.toggle()
                    } label: {
                        Label("Details", systemImage: "sidebar.trailing")
                    }
                    .accessibilityLabel(showInspector ? "Details ausblenden" : "Details einblenden")
                }
            }
            .inspector(isPresented: Binding(
                get: { showInspector && !inspectorBeside && !isCompact },
                set: { showInspector = $0 }
            )) {
                InspectorView(draft: draft, pipeline: pipeline)
                    .inspectorColumnWidth(min: 300, ideal: 340, max: 460)
            }
            .onAppear {
                rootSelection.inspectorDraftID = draft.id
                // Hängt der Entwurf ohne Lebenszeichen in „Schreibt…“ (anderes Gerät weg)? Dann freigeben.
                ModelContainerFactory.repairIfStuck(draft, isRunningHere: app.isPipelineRunning(for: draft.id))
            }
            .onDisappear {
                if rootSelection.inspectorDraftID == draft.id { rootSelection.inspectorDraftID = nil }
            }
            // Liegt der Post schon in WordPress, kurz nachsehen, ob er dort inzwischen veröffentlicht wurde (gedrosselt).
            .task(id: draft.id) {
                guard draft.wpPostID != nil, let context = draft.modelContext else { return }
                await app.syncRemoteStatus(in: context)
            }
            .sheet(isPresented: $showHistory) {
                HistoryView(draft: draft, pipeline: pipeline)
                    .measuresDisplayFold()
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
                toggleInspector: { showInspector.toggle() },
                // Sortieren und „Erst Gliederung“ nur vor der Gliederung – danach würden sie Bearbeitetes überschreiben.
                canSortThoughts: !pipeline.isRunning && app.claude != nil && pipeline.isInBriefingStage
                    && draft.effectiveThoughts.nonEmpty != nil,
                sortThoughts: { pipeline.sortThoughts() },
                // ⌘↩: im Briefing „Los, schreib!“, in der Gliederung „Text schreiben“ aus der vorhandenen Gliederung.
                canWriteDirectly: !pipeline.isRunning && app.claude != nil
                    && (pipeline.isInBriefingStage
                        ? (draft.effectiveThoughts.nonEmpty != nil || draft.topic.nonEmpty != nil)
                        : draft.phase == .outline && draft.outline != nil),
                writeDirectly: { requestWrite(pipeline) },
                canOutlineFirst: !pipeline.isRunning && app.claude != nil && pipeline.isInBriefingStage
                    && draft.topic.nonEmpty != nil,
                outlineFirst: { pipeline.makeOutline() },
                showHistory: { showHistory = true }
            ))
            .confirmationDialog("Text neu schreiben?", isPresented: $confirmsRewrite, titleVisibility: .visible) {
                Button("Neu schreiben", role: .destructive) {
                    if rewritesFromOutline { pipeline.writeDraft() } else { pipeline.writeDirectly() }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Es gibt schon einen Text zu diesem Entwurf. Ich ersetze ihn durch eine neue Fassung.")
            }
            .sheet(isPresented: $savesAsTemplate) {
                TemplateEditorView(template: .custom(from: draft)) { TemplateStore.shared.save($0) }
            }
            // VoiceOver: Beginn, Schrittwechsel, Ende und „Neue Fassung – Rückgängig möglich“ ansagen.
            .announcesProgress(of: pipeline)
            .onChange(of: draft.markdown) {
                // Entprellt: nicht bei jedem Tastendruck/Stream-Häppchen alle Listen neu sortieren.
                touchTask?.cancel()
                touchTask = Task {
                    guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
                    touch()
                    // Beim Tippen gelegentlich eine Fassung sichern (gedrosselt, nicht während Claude schreibt).
                    if !pipeline.isRunning {
                        DraftHistoryStore.shared.recordTyping(draft.markdown, for: draft.id)
                    }
                }
            }
            .onDisappear {
                guard let pending = touchTask else { return }
                pending.cancel()
                touch()
                // Letzte Tipp-Pause nicht verlieren (gleiche Drosselung wie beim Tippen).
                if !pipeline.isRunning, draft.modelContext != nil, !draft.isDeleted {
                    DraftHistoryStore.shared.recordTyping(draft.markdown, for: draft.id)
                }
            }
            .onChange(of: pipeline.step) { oldStep, newStep in
                // Nach dem Schreiben die Details zeigen – Titel & Tags sind jetzt da.
                if oldStep == .metadata, newStep == .idle, draft.phase == .editing { showInspector = true }
            }
    }

    /// „Los, schreib!“ – mit Rückfrage, wenn dabei ein vorhandener Text ersetzt würde.
    /// In der Gliederung schreibt ⌘↩ aus der vorhandenen Gliederung (keine neue), sonst „Los, schreib!“.
    private func requestWrite(_ pipeline: DraftPipeline) {
        let fromOutline = draft.phase == .outline
        guard fromOutline || pipeline.isInBriefingStage else { return }
        if pipeline.hasExistingText {
            rewritesFromOutline = fromOutline
            confirmsRewrite = true
        } else if fromOutline {
            pipeline.writeDraft()
        } else {
            pipeline.writeDirectly()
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
            // „Kopf ausleeren“: Gedanken einkippen, sortieren lassen, Rückfragen beantworten, losschreiben.
            BriefingView(draft: draft, pipeline: pipeline) { requestWrite(pipeline) }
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
            Divider()
            Button("Social-Teaser schreiben…", systemImage: "megaphone") { showsSocialTeasers = true }
            #if os(iOS)
            // Auf dem iPhone ist in der Symbolleiste kein Platz für einen eigenen Knopf (sonst Überlauf „…“,
            // der die Umschaltung Text/Vorschau verdeckt) – der Verlauf hängt deshalb hier.
            Divider()
            Button("Versionsverlauf…", systemImage: "clock.arrow.circlepath") { showHistory = true }
            #endif
        } label: {
            Label("Teilen", systemImage: "square.and.arrow.up")
        }
        .accessibilityLabel("Teilen oder exportieren")
        .help("Als Markdown oder HTML teilen, Gutenberg-HTML kopieren, Social-Teaser schreiben")
        .sheet(isPresented: $showsSocialTeasers) {
            SocialTeaserSheet(draft: draft)
                .measuresDisplayFold()
        }
    }

    /// Zurückspringen zu früheren Schritten, ohne etwas zu verlieren. Fester Name und festes Symbol – der aktuelle
    /// Schritt ist im Menü abgehakt.
    private var phaseMenu: some View {
        let current = currentStep
        return Menu {
            Button {
                draft.phase = .briefing
            } label: {
                stepLabel("Gedanken", symbol: Phase.briefing.symbol, isCurrent: current == 0)
            }
            Button {
                draft.phase = .outline
            } label: {
                stepLabel("Gliederung", symbol: Phase.outline.symbol, isCurrent: current == 1)
            }
            .disabled(draft.outline == nil)
            Button {
                draft.phase = draft.wpPostID == nil ? .editing : .inWordPress
            } label: {
                stepLabel("Text", symbol: Phase.editing.symbol, isCurrent: current == 2)
            }
            .disabled(draft.markdown.nonEmpty == nil || draft.phase.hasText)
            Divider()
            Button("Als Vorlage speichern …", systemImage: "doc.on.doc") { savesAsTemplate = true }
        } label: {
            Label("Schritt", systemImage: "arrow.triangle.branch")
                #if os(macOS)
                .labelStyle(.titleAndIcon)
                #endif
        }
        .disabled(app.pipeline(for: draft).isRunning || draft.phase.isLiveOrScheduled)
        .help("Zu einem früheren Schritt zurück – es geht nichts verloren")
        .accessibilityLabel("Schritt wechseln, aktuell \(draft.phase.label)")
    }

    /// 0 = Gedanken/Briefing, 1 = Gliederung, 2 = Text.
    private var currentStep: Int {
        switch draft.phase {
        case .idea, .briefing: 0
        case .outline: 1
        default: 2
        }
    }

    private func stepLabel(_ title: String, symbol: String, isCurrent: Bool) -> some View {
        Label(title, systemImage: isCurrent ? "checkmark" : symbol)
    }
}

#if os(iOS)
/// iPhone: Details eines Entwurfs als Sheet, präsentiert von der Wurzel (siehe `DraftDetailView.isCompact`).
struct CompactInspectorSheet: View {
    let draftID: UUID
    @Environment(AppModel.self) private var app
    @Environment(RootSelection.self) private var rootSelection
    @Query private var drafts: [Draft]

    var body: some View {
        if let draft = drafts.first(where: { $0.id == draftID }) {
            // Eigene Kopfzeile statt NavigationStack: Im Sheet blendet iOS dessen Leiste aus.
            InspectorView(draft: draft, pipeline: app.pipeline(for: draft))
                .safeAreaInset(edge: .top, spacing: 0) {
                    HStack {
                        Text("Details")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button("Fertig") { rootSelection.showsInspector = false }
                            .buttonStyle(.glassProminent)
                            .tint(.accentColor)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 8)
                }
                .presentationDetents([.medium, .large])
        }
    }
}
#endif
