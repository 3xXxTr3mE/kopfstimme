import SwiftUI
import SwiftData
import KopfstimmeKit

/// Ein Text – immer die Schreibfläche, darüber die einklappbaren „Notizen zum Text“. Rechts oben „Prüfen“
/// (iPhone: Blatt, iPad/Mac: Rand „Claude am Rand“) und „Veröffentlichen“ (Blatt).
struct DraftDetailView: View {
    @Bindable var draft: Draft
    @Environment(AppModel.self) private var app
    @Environment(RootSelection.self) private var rootSelection
    /// iPhone Duo aufgeklappt: „Prüfen“ steht auf der anderen Falzseite statt in einer eigenen Spalte.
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
    /// Höhe für Notizen und Schreibfläche zusammen (siehe `NotesLayout`).
    @State private var availableHeight: CGFloat = 600
    /// Tippst du gerade in den Notizen oder in der Schreibfläche? Danach teilen sich beide den Platz.
    /// Wird über `WritingFocusReader` gespiegelt – ein `@FocusedValue` direkt hier würde bei jeder Aktualisierung
    /// den ganzen Bildschirm samt Formular neu aufbauen (Endlosschleife).
    @State private var writingFocus: NotesLayout.Focus = .none
    /// Höhe des ganzen Fensters bzw. Displays (samt Leisten und Tastatur) – danach wählt das Diktat-Blatt seine Höhe.
    @State private var containerHeight: CGFloat = 900
    /// Höhe, die für die Schreibfläche übrig bleibt.
    @State private var editorHeight: CGFloat = 600

    /// Die Notizen haben den Fokus und lassen der Schreibfläche nur einen Streifen. Mit Hysterese (siehe
    /// `updateEditorRecedes`), damit die Fläche an der Schwelle nicht flackert, während Tastatur oder Fenster animieren.
    @State private var editorRecedes = false

    private func updateEditorRecedes() {
        let threshold = NotesLayout.editorReserve + 40
        let recedes: Bool
        if writingFocus != .notes {
            recedes = false
        } else if editorRecedes {
            recedes = editorHeight < threshold + 40   // erst bei deutlich mehr Platz wieder zeigen
        } else {
            recedes = editorHeight < threshold
        }
        if recedes != editorRecedes { editorRecedes = recedes }
    }
    /// Social-Teaser (Mastodon, Bluesky, Instagram, Newsletter) als Blatt.
    @State private var showsSocialTeasers = false
    /// Versionsverlauf (lokal, siehe `DraftHistoryStore`).
    @State private var showHistory = false
    /// Vorschau statt Schreibfläche (aus dem „…“-Menü).
    @State private var showsPreview = DemoData.showsPreview
    /// Der Falz teilt den Editor (Text und Vorschau nebeneinander) – dann ist „Vorschau“ im Menü überflüssig.
    @State private var editorFoldSplit = false
    /// „Als Vorlage speichern“ offen.
    @State private var savesAsTemplate = false
    /// Diktat in den Text (optional als Antwort auf eine Frage).
    @State private var dictation: DictationRequest?
    /// Antwort auf eine Frage tippen.
    @State private var typedAnswer: TextQuestion?
    /// Rechte Spalte auf iPad/Mac: Claude am Rand oder Details.

    /// Ein Diktat-Wunsch: Bezugsfrage und Fokus zum Zeitpunkt des Tippens.
    struct DictationRequest: Identifiable {
        let id = UUID()
        let question: TextQuestion?
        let focus: CoAuthorTarget
    }

    /// Karten stehen in der rechten Spalte (iPad/Mac mit offener Spalte). Auf dem aufgeklappten Duo und auf dem
    /// iPhone stehen sie im Text.
    private var cardsInMargin: Bool {
        showInspector && !inspectorBeside && !isCompact
    }

    /// „Prüfen“/Rand offen – gemeinsam mit der Wurzel, damit es das Auf- und Zuklappen des Duo übersteht.
    private var showInspector: Bool {
        get { rootSelection.showsInspector }
        nonmutating set { rootSelection.showsInspector = newValue }
    }

    /// Kompakte Breite: Die Wurzel zeigt „Prüfen“ als Blatt (`ReviewSheet`) – ein Sheet dieser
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
            #if os(macOS)
            // Papier auch unter der Titelleiste – sonst steht dort ein weißer bzw. grauer Fensterstreifen.
            .background(Paper.ground.ignoresSafeArea())
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            #endif
            .navigationTitle(draft.listTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { toolbarContent }
            .inspector(isPresented: Binding(
                get: { showInspector && !inspectorBeside && !isCompact },
                set: { showInspector = $0 }
            )) {
                marginColumn(pipeline)
                    .inspectorColumnWidth(min: 300, ideal: 340, max: 460)
            }
            .sheet(item: $dictation) { request in
                TextDictationSheet(question: request.question, containerHeight: containerHeight,
                                   busyReason: { pipeline.busyReason },
                                   onFinish: { spoken in finishDictation(spoken, request: request, pipeline: pipeline) },
                                   onLost: { pipeline.rescueSpoken($0) })
                .measuresDisplayFold()
            }
            .sheet(item: $typedAnswer) { question in
                TypedAnswerSheet(question: question, busyReason: { pipeline.busyReason }) { text in
                    pipeline.integrate(spoken: text, question: question)
                }
            }
            #if DEBUG
            .task(id: draft.id) { seedCoAuthorDemo(pipeline) }
            .task(id: draft.id) { await openDemoSheet() }
            #endif
            .onAppear {
                rootSelection.inspectorDraftID = draft.id
                if DemoData.showsPublish, rootSelection.publishDraftID == nil, DemoData.isOpenTarget(draft) {
                    rootSelection.publishDraftID = draft.id
                }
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
                toggleInspector: toggleMargin,
                showPublish: { rootSelection.publishDraftID = draft.id },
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
    }

    /// ⌥⌘I – nur dort, wo es einen Rand gibt (nicht auf dem iPhone).
    private var toggleMargin: (@MainActor () -> Void)? {
        if isCompact { return nil }
        let selection = rootSelection
        return { selection.showsInspector.toggle() }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
            ToolbarItem(placement: .primaryAction) {
                moreMenu
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showInspector.toggle()
                } label: {
                    Label("Prüfen", systemImage: "checkmark.seal")
                }
                .accessibilityLabel(isCompact ? "Prüfen"
                                    : (showInspector ? "Claude am Rand ausblenden" : "Claude am Rand einblenden"))
                .help(isCompact ? "Lesbarkeit, Links, Stil- und Faktencheck" : "Claude am Rand ein/aus (⌥⌘I)")
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                Button {
                    rootSelection.publishDraftID = draft.id
                } label: {
                    #if os(iOS)
                    PublishArrowLabel()
                    #else
                    Label("Veröffentlichen", systemImage: "arrow.up")
                        .foregroundStyle(Paper.onAccent)
                    #endif
                }
                .buttonStyle(.glassProminent)
                .tint(Paper.accent)
                .help("Veröffentlichen, planen oder als Entwurf senden (⇧⌘P)")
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
        // Hat Inhalt bekommen: nie mehr als leeres Blatt aufräumen, auch wenn er später wieder geleert wird.
        if !draft.hasNeverHadContent { LocalBlankSheets.forget(draft.id) }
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
                       availableHeight: availableHeight,
                       focus: writingFocus) { requestWrite(pipeline) }
            EditorView(draft: draft, pipeline: pipeline,
                       cardsInMargin: cardsInMargin,
                       onDictate: { question, focus in dictation = DictationRequest(question: question, focus: focus) },
                       onType: { typedAnswer = $0 },
                       onWriteWhole: { requestWrite(pipeline) },
                       canWriteWhole: !pipeline.isRunning && app.claude != nil && pipeline.isInBriefingStage
                           && (draft.effectiveThoughts.nonEmpty != nil || draft.topic.nonEmpty != nil),
                       showsPreview: $showsPreview,
                       foldSplitActive: $editorFoldSplit)
                // Schreiben die Notizen den Platz voll (Fokus in einem Notizfeld), tritt die Schreibfläche
                // zurück – bis ganz auf null, ohne dass Leiste oder Text über die Notizen ragen.
                .frame(minHeight: 0)
                .clipped()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { editorHeight = $0; updateEditorRecedes() }
                // Nur noch ein Streifen übrig (Notizfeld mit Tastatur): ganz ausblenden statt einer halben Leiste.
                .opacity(editorRecedes ? 0 : 1)
                .allowsHitTesting(!editorRecedes)
                .accessibilityHidden(editorRecedes)
        }
        .background(Paper.ground)
        .background { WritingFocusReader(focus: $writingFocus) }
        .onChange(of: writingFocus) { updateEditorRecedes() }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { availableHeight = $0 }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
        } action: { containerHeight = $0 }
    }

    /// Rechte Spalte (iPad/Mac, „Werkbank“): oben Claude am Rand (laufende Aktion, Vorschlag, Weiter, Fragen),
    /// darunter „Prüfen“. Ohne Co-Autor-Inhalt bleibt oben nur eine schmale Kopfzeile.
    private func marginColumn(_ pipeline: DraftPipeline) -> some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                if ClaudeMarginView.hasContent(pipeline) {
                    ClaudeMarginView(draft: draft, pipeline: pipeline,
                                     onTell: { dictation = DictationRequest(question: $0, focus: .whole) },
                                     onType: { typedAnswer = $0 },
                                     maxHeight: geometry.size.height * 0.6)
                } else {
                    ClaudeMarginView.EmptyHeader()
                }
                Divider()
                ReviewPanel(draft: draft, pipeline: pipeline)
            }
        }
        .background(Paper.margin)
    }

    /// Diktat fertig: leeres Blatt → direkt als Text; sonst baut Claude es als Vorschlag ein.
    /// `false`: gerade nicht möglich – das Blatt bleibt offen und behält das Gesagte.
    private func finishDictation(_ spoken: String, request: DictationRequest, pipeline: DraftPipeline) -> Bool {
        if request.question == nil, draft.markdown.nonEmpty == nil {
            return pipeline.adoptDictationAsText(spoken)
        } else if app.claude != nil {
            return pipeline.integrate(spoken: spoken, question: request.question, focus: request.focus)
        } else {
            // Ohne Claude: ans Ende hängen statt das Gesagte zu verlieren.
            return pipeline.applyEdit(draft.markdown.trimmed + "\n\n" + spoken, label: "Vor dem Diktat")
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

    /// `-demoSheet history|teaser|template`: Blatt aus dem Mehr-Menü gleich offen (Layout-Prüfung ohne Tippen).
    private func openDemoSheet() async {
        guard DemoData.opensDraft, DemoData.isOpenTarget(draft),
              let sheet = UserDefaults.standard.string(forKey: "demoSheet") else { return }
        try? await Task.sleep(for: .milliseconds(500))
        switch sheet {
        case "history": showHistory = true
        case "teaser": showsSocialTeasers = true
        case "template": savesAsTemplate = true
        default: break
        }
    }
    #endif

    /// Mehr-Menü „…“: Vorschau, Verlauf, Teilen, Social-Teaser, Als Vorlage speichern, Löschen.
    private var moreMenu: some View {
        let hasText = draft.markdown.nonEmpty != nil
        return Menu {
            Button(showsPreview ? "Zurück zum Text" : "Vorschau", systemImage: showsPreview ? "pencil.line" : "eye") {
                showsPreview.toggle()
            }
            .disabled((!hasText && !showsPreview) || editorFoldSplit)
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
        .help("Vorschau, Verlauf, Teilen, Social-Teaser, als Vorlage speichern, löschen")
        .sheet(isPresented: $showsSocialTeasers) {
            SocialTeaserSheet(draft: draft)
                .measuresDisplayFold()
        }
    }
}

#if os(iOS)
/// Pfeil des Veröffentlichen-Knopfs in `Paper.onAccent`. iOS färbt Symbole in Symbolleisten-Knöpfen mit
/// `.glassProminent` immer weiß – `foregroundStyle` und Palette-Darstellung werden übergangen. Bei hellen Akzenten im
/// Dunkelmodus war das kaum zu sehen. Ein Bild mit fester Farbe (`alwaysOriginal`) färbt die Leiste nicht um.
private struct PublishArrowLabel: View {
    @Environment(\.self) private var environment

    var body: some View {
        let color = UIColor(Color(Paper.onAccent.resolve(in: environment)))
        let config = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        let image = UIImage(systemName: "arrow.up", withConfiguration: config)?
            .withTintColor(color, renderingMode: .alwaysOriginal)
        Label {
            Text("Veröffentlichen")
        } icon: {
            if let image { Image(uiImage: image) } else { Image(systemName: "arrow.up") }
        }
    }
}
#endif
