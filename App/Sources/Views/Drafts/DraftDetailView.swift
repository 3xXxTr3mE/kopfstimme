import SwiftUI
import SwiftData
import KopfstimmeKit

/// Ein Text – immer die Schreibfläche, darüber die einklappbaren „Notizen zum Text“. Inspector für Metadaten.
struct DraftDetailView: View {
    @Bindable var draft: Draft
    @Environment(AppModel.self) private var app
    @Environment(RootSelection.self) private var rootSelection
    /// iPhone Duo aufgeklappt: Die Details stehen auf der anderen Falzseite statt in einer eigenen Spalte.
    @Environment(\.showsInspectorBesideDraft) private var inspectorBeside
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var touchTask: Task<Void, Never>?
    /// „Ganz schreiben“, obwohl schon Text da ist – erst nachfragen.
    @State private var confirmsRewrite = false
    /// „Löschen“ aus dem Mehr-Menü – erst nachfragen.
    @State private var confirmsDelete = false
    /// Höhe der Schreibfläche – die aufgeklappten Notizen nehmen höchstens gut die Hälfte davon.
    @State private var availableHeight: CGFloat = 600
    /// Social-Teaser (Mastodon, Bluesky, Instagram, Newsletter) als Blatt.
    @State private var showsSocialTeasers = false
    /// Versionsverlauf (lokal, siehe `DraftHistoryStore`).
    @State private var showHistory = false
    /// „Als Vorlage speichern“ offen.
    @State private var savesAsTemplate = false
    /// Diktat in den Text (optional als Antwort auf eine Frage).
    @State private var dictation: DictationRequest?
    /// Antwort auf eine Frage tippen.
    @State private var typedAnswer: TextQuestion?
    /// Rechte Spalte auf iPad/Mac: Claude am Rand oder Details.
    @State private var marginTab: MarginTab = DemoData.showsInspector ? .details : .claude

    enum MarginTab: String, CaseIterable, Identifiable {
        case claude = "Claude"
        case details = "Details"
        var id: String { rawValue }
    }

    /// Ein Diktat-Wunsch: Bezugsfrage und Fokus zum Zeitpunkt des Tippens.
    struct DictationRequest: Identifiable {
        let id = UUID()
        let question: TextQuestion?
        let focus: CoAuthorFocus
    }

    /// Karten stehen in der rechten Spalte (iPad/Mac mit offener Spalte, Reiter „Claude“). Auf dem aufgeklappten
    /// Duo und auf dem iPhone stehen sie im Text.
    private var cardsInMargin: Bool {
        showInspector && !inspectorBeside && !isCompact && marginTab == .claude
    }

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
            #endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    moreMenu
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
            .inspector(isPresented: Binding(
                get: { showInspector && !inspectorBeside && !isCompact },
                set: { showInspector = $0 }
            )) {
                marginColumn(pipeline)
                    .inspectorColumnWidth(min: 300, ideal: 340, max: 460)
            }
            .sheet(item: $dictation) { request in
                TextDictationSheet(question: request.question) { spoken in
                    finishDictation(spoken, request: request, pipeline: pipeline)
                }
                .measuresDisplayFold()
            }
            .sheet(item: $typedAnswer) { question in
                TypedAnswerSheet(question: question) { text in
                    pipeline.integrate(spoken: text, question: question)
                }
            }
            .onChange(of: pipeline.textQuestions.count) { old, new in
                // iPad/Mac: Neue Fragen erscheinen am Rand, wenn die Spalte schon offen ist.
                if new > old, showInspector, !isCompact, !inspectorBeside { marginTab = .claude }
            }
            #if DEBUG
            .task(id: draft.id) { seedCoAuthorDemo(pipeline) }
            #endif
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
                // Sortieren und „Ganz schreiben“ nur, solange es noch keinen Text gibt – danach überschrieben sie
                // Geschriebenes (siehe `DraftPipeline.isInBriefingStage`).
                canSortThoughts: !pipeline.isRunning && app.claude != nil && pipeline.isInBriefingStage
                    && draft.effectiveThoughts.nonEmpty != nil,
                sortThoughts: { pipeline.sortThoughts() },
                canWriteDirectly: !pipeline.isRunning && app.claude != nil && pipeline.isInBriefingStage
                    && (draft.effectiveThoughts.nonEmpty != nil || draft.topic.nonEmpty != nil),
                writeDirectly: { requestWrite(pipeline) },
                showHistory: { showHistory = true }
            ))
            .confirmationDialog("Text neu schreiben?", isPresented: $confirmsRewrite, titleVisibility: .visible) {
                Button("Neu schreiben", role: .destructive) { pipeline.writeDirectly() }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Es gibt schon einen Text. Ich ersetze ihn durch eine neue Fassung aus deinen Notizen.")
            }
            .confirmationDialog("„\(draft.listTitle)“ löschen?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) { deleteText() }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text(draft.wpPostID != nil
                     ? "Der Text verschwindet aus Kopfstimme auf all deinen Geräten. Der Post in WordPress bleibt, wo er ist."
                     : "Der Text verschwindet auf all deinen Geräten.")
            }
            .sheet(isPresented: $savesAsTemplate) {
                TemplateEditorView(template: .custom(from: draft)) { TemplateStore.shared.save($0) }
            }
            // VoiceOver: Beginn, Schrittwechsel, Ende und „Neue Fassung – Rückgängig möglich“ ansagen.
            .announcesProgress(of: pipeline)
            .onChange(of: draft.markdown) {
                // Getippt in einer alten Idee, einem Briefing oder einer Gliederung: Das ist jetzt ein Text.
                if !pipeline.isRunning {
                    let next = Draft.phaseAfterTyping(draft.phase, hasText: draft.markdown.nonEmpty != nil)
                    if next != draft.phase { draft.phase = next }
                }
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

    /// „Ganz schreiben“ aus den Notizen – mit Rückfrage, wenn dabei ein vorhandener Text ersetzt würde.
    private func requestWrite(_ pipeline: DraftPipeline) {
        guard pipeline.isInBriefingStage else { return }
        if pipeline.hasExistingText {
            confirmsRewrite = true
        } else {
            pipeline.writeDirectly()
        }
    }

    private func touch() {
        touchTask = nil
        guard draft.modelContext != nil, !draft.isDeleted else { return }
        draft.updatedAt = .now
    }

    private func deleteText() {
        touchTask?.cancel()
        touchTask = nil
        if rootSelection.openDraftID == draft.id { rootSelection.openDraftID = nil }
        #if os(iOS)
        // iPhone: erst zurück zur Liste, dann löschen. In der Split-Ansicht verschwindet der Text von selbst.
        if isCompact { dismiss() }
        #endif
        let doomed = draft
        Task { await TextRemoval.delete(doomed, app: app, context: context) }
    }

    /// Schreibfläche mit den einklappbaren Notizen darüber – für jede Phase dieselbe.
    private func content(_ pipeline: DraftPipeline) -> some View {
        VStack(spacing: 0) {
            NotesPanel(draft: draft, pipeline: pipeline,
                       maxExpandedHeight: max(220, availableHeight * 0.55)) { requestWrite(pipeline) }
            EditorView(draft: draft, pipeline: pipeline,
                       cardsInMargin: cardsInMargin,
                       onDictate: { question, focus in dictation = DictationRequest(question: question, focus: focus) },
                       onType: { typedAnswer = $0 },
                       onWriteWhole: { requestWrite(pipeline) },
                       canWriteWhole: !pipeline.isRunning && app.claude != nil && pipeline.isInBriefingStage
                           && (draft.effectiveThoughts.nonEmpty != nil || draft.topic.nonEmpty != nil))
        }
        .background(Paper.ground)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { availableHeight = $0 }
    }

    /// Rechte Spalte (iPad/Mac): „Claude am Rand“ oder Details.
    private func marginColumn(_ pipeline: DraftPipeline) -> some View {
        VStack(spacing: 0) {
            Picker("Spalte", selection: $marginTab) {
                ForEach(MarginTab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            switch marginTab {
            case .claude:
                ClaudeMarginView(draft: draft, pipeline: pipeline,
                                 onTell: { dictation = DictationRequest(question: $0, focus: .whole) },
                                 onType: { typedAnswer = $0 },
                                 onReview: { marginTab = .details })
            case .details:
                // A4: ReviewPanel – bis dahin die bisherigen Details.
                InspectorView(draft: draft, pipeline: pipeline)
            }
        }
        .background(Paper.margin)
    }

    /// Diktat fertig: leeres Blatt → direkt als Text; sonst baut Claude es als Vorschlag ein.
    private func finishDictation(_ spoken: String, request: DictationRequest, pipeline: DraftPipeline) {
        if request.question == nil, draft.markdown.nonEmpty == nil {
            pipeline.adoptDictationAsText(spoken)
        } else if app.claude != nil {
            pipeline.integrate(spoken: spoken, question: request.question, focus: request.focus)
        } else {
            // Ohne Claude: ans Ende hängen statt das Gesagte zu verlieren.
            pipeline.applyEdit(draft.markdown.trimmed + "\n\n" + spoken, label: "Vor dem Diktat")
        }
    }

    #if DEBUG
    /// `-demoSuggestion organize|polish`, `-demoQuestions YES`: Vorschlag bzw. Fragen ohne Netz (siehe `DemoData`).
    private func seedCoAuthorDemo(_ pipeline: DraftPipeline) {
        guard DemoData.isOpenTarget(draft), pipeline.pendingSuggestion == nil, pipeline.textQuestions.isEmpty,
              let demo = DemoData.coAuthorDemo(for: draft.markdown) else { return }
        pipeline.seedDemo(suggestion: demo.suggestion, continuation: demo.continuation, questions: demo.questions)
        if DemoData.showsDictation { dictation = DictationRequest(question: demo.questions.first, focus: .whole) }
    }
    #endif

    /// Mehr-Menü „…“: Verlauf, Teilen, Social-Teaser, Als Vorlage speichern, Löschen.
    private var moreMenu: some View {
        let hasText = draft.markdown.nonEmpty != nil
        return Menu {
            Button("Versionsverlauf…", systemImage: "clock.arrow.circlepath") { showHistory = true }
                .disabled(!hasText && !DraftHistoryStore.shared.hasVersions(for: draft.id))
            if hasText {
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
                Button("Social-Teaser schreiben…", systemImage: "megaphone") { showsSocialTeasers = true }
            }
            Button("Als Vorlage speichern …", systemImage: "doc.on.doc") { savesAsTemplate = true }
            Divider()
            Button("Löschen…", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                .disabled(app.pipeline(for: draft).isRunning)
        } label: {
            Label("Mehr", systemImage: "ellipsis")
        }
        .accessibilityLabel("Mehr zum Text")
        .help("Verlauf, Teilen, Social-Teaser, als Vorlage speichern, löschen")
        .sheet(isPresented: $showsSocialTeasers) {
            SocialTeaserSheet(draft: draft)
                .measuresDisplayFold()
        }
    }
}

#if os(iOS)
/// iPhone: Details eines Textes als Sheet, präsentiert von der Wurzel (siehe `DraftDetailView.isCompact`).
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
