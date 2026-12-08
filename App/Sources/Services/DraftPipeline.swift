import Foundation
import Observation
import SwiftData
import KopfstimmeKit

/// Zustandsmaschine für einen Entwurf: Gliederung → Schreiben (Streaming) → Stil-Check → Metadaten → WordPress.
/// Immer nur ein Schritt gleichzeitig; jeder Schritt lässt sich abbrechen.
@Observable @MainActor
final class DraftPipeline {
    enum Step: Equatable {
        case idle, extracting, outlining, writing, critiquing, metadata, rewriting, uploading, publishing, learning
    }

    /// Was beim Umschreiben ersetzt wird.
    enum RewriteTarget: Equatable, Sendable {
        case whole
        /// Absatz Nr. `index` (wie `MarkdownTools.paragraphs(in:)`) mit seinem Text zum Abgleich.
        case passage(index: Int, text: String)
    }

    private enum Operation: Sendable {
        case extract, quickWrite, outline, writeAll, critique, metadata, push, detachAndPush, updateLive, learn
        case rewrite(QuickRewrite, RewriteTarget)
        case publish(Date?)
    }

    let draft: Draft
    private unowned let app: AppModel
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Eigener Claude-Client des laufenden Schritts – sein Hauptbuch zählt nur die Kosten dieses Entwurfs.
    @ObservationIgnored private var client: ClaudeClient?
    /// Dieselben Beispiele für Gliederung und Text – teilt sich so den Prompt-Cache.
    @ObservationIgnored private var cachedExamples: [WPPost]?

    private(set) var step: Step = .idle
    private(set) var progressText = ""
    var errorMessage: String?
    /// Vorherige Fassung für „Rückgängig“ nach Neu-Schreiben, Stil-Check oder Umschreiben.
    /// Liegt im Entwurf (`previousMarkdown`) und übersteht damit auch einen App-Neustart.
    var undoMarkdown: String? {
        draft.previousMarkdown.isEmpty ? nil : draft.previousMarkdown
    }
    /// Passende KI-Fassung zu `undoMarkdown`, damit das Lernen nach „Rückgängig“ stimmt (nur im Speicher).
    @ObservationIgnored private var undoAIMarkdown: String?
    /// `true`, nachdem `undo()` getauscht hat: Ein weiterer Tipp stellt die KI-Fassung wieder her
    /// (Beschriftung „Wiederherstellen“ statt „Rückgängig“).
    private(set) var isRedoAvailable = false
    /// Der verknüpfte Post (Altbestand ohne Blog-Vermerk) passt nicht zu diesem Entwurf – erst entscheiden.
    private(set) var remoteIdentityUnclear = false
    /// Text direkt nach der letzten Änderung durch die Pipeline oder `undo()` – weicht `draft.markdown` davon ab,
    /// hat der Nutzer getippt (siehe `userDidEdit()`).
    @ObservationIgnored private var programmaticMarkdown: String?
    /// Steht schon Text im Entwurf? Dann sollte die UI vor „Neu schreiben“ nachfragen.
    var hasExistingText: Bool { draft.markdown.nonEmpty != nil }
    /// Zählt neue Gliederungen hoch, damit der Editor seinen lokalen Stand verwirft.
    private(set) var outlineGeneration = 0
    private(set) var lastLearnings: [String] = []

    var isRunning: Bool { step != .idle }
    var isWriting: Bool { step == .writing }
    /// Stil-Check und Umschreiben ersetzen den Text – solange ist der Editor gesperrt.
    var locksText: Bool { step == .critiquing || step == .rewriting }

    /// Keine Modelländerungen hier – die Pipeline entsteht aus einem View-Body heraus.
    /// „In ‚Schreibt…‘ hängen geblieben“ repariert `ModelContainerFactory` einmalig beim Start.
    init(draft: Draft, app: AppModel) {
        self.draft = draft
        self.app = app
    }

    /// Der Entwurf existiert noch (nicht gelöscht) – sonst darf nichts mehr hineingeschrieben werden.
    private var isDraftAlive: Bool {
        draft.modelContext != nil && !draft.isDeleted
    }

    /// Abbruch prüfen und sicherstellen, dass der Entwurf noch da ist.
    private func checkpoint() throws {
        try Task.checkCancellation()
        guard isDraftAlive else { throw CancellationError() }
    }

    // MARK: Öffentliche Aktionen

    /// „Gedanken sortieren“: macht aus `thoughts` ein Briefing plus Rückfragen (Idee → Briefing).
    func sortThoughts() { launch(.extract, step: .extracting, text: Self.extractingText) }
    /// Sortieren und „Ganz schreiben“ aus den Notizen gibt es nur, solange es noch keinen Text gibt: bei Idee und
    /// Briefing immer, bei Gliederung und Feinschliff nur mit leerem Text und ohne WordPress-Post. So überschreiben
    /// beide nie Geschriebenes, und nichts, was schon in WordPress liegt.
    var isInBriefingStage: Bool { Self.isBriefingStage(draft.phase, markdown: draft.markdown, wpPostID: draft.wpPostID) }

    nonisolated static func isBriefingStage(_ phase: Phase, markdown: String, wpPostID: Int?) -> Bool {
        switch phase {
        case .idea, .briefing:
            return true
        case .outline, .editing:
            return wpPostID == nil && markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .writing, .inWordPress, .scheduled, .published:
            return false
        }
    }

    /// „Ganz schreiben“: ggf. erst sortieren, dann Gliederung (ohne Wechsel in die Gliederungsansicht), dann Text.
    func writeDirectly() {
        let sortsFirst = needsSortingBeforeWriting
        launch(.quickWrite, step: sortsFirst ? .extracting : .outlining,
               text: sortsFirst ? Self.extractingText : Self.outliningText)
    }
    func makeOutline() { launch(.outline, step: .outlining, text: Self.outliningText) }

    /// „Ganz schreiben“ sortiert vorher, wenn neue Gedanken da sind oder noch kein Thema feststeht.
    var needsSortingBeforeWriting: Bool { draft.hasUnsortedThoughts || draft.topic.nonEmpty == nil }

    static let extractingText = "Ich sortiere deine Gedanken…"
    static let outliningText = "Ich baue die Gliederung…"

    func writeDraft() { launch(.writeAll, step: .writing, text: "Schreibt gerade…") }
    func critique() { launch(.critique, step: .critiquing, text: "Stil-Check läuft…") }
    func generateMetadata() { launch(.metadata, step: .metadata, text: "Titel, Tags & SEO…") }
    func rewrite(_ kind: QuickRewrite, target: RewriteTarget) {
        launch(.rewrite(kind, target), step: .rewriting, text: "Schreibe um: \(kind.label)…")
    }
    /// Legt den Post als **Entwurf** an bzw. aktualisiert ihn. Nie für Live-Posts.
    func pushDraft() { launch(.push, step: .uploading, text: "Ab nach WordPress…") }
    /// „Als neuen Post anlegen“: löst den Entwurf vom Post im anderen (bzw. nicht sicher zugeordneten) Blog und
    /// legt ihn im verbundenen Blog frisch als **Entwurf** an. Nur nach Bestätigung in der UI aufrufen.
    /// Der alte Post bleibt, wo er ist – gelöscht wird nichts.
    func detachFromOtherBlogAndPush() { launch(.detachAndPush, step: .uploading, text: "Lege den Post neu an…") }

    /// Host des Blogs, zu dem der verknüpfte Post gehört, wenn das nicht der verbundene ist (sonst `nil`).
    var otherBlogHost: String? {
        guard let stored = draft.wpSiteHost, let current = app.currentSiteHost, stored != current else { return nil }
        return stored
    }

    /// Zeigt der Inspector „Als neuen Post anlegen…“? Bei fremdem Blog oder nach unklarer Zuordnung.
    var offersDetach: Bool {
        draft.wpPostID != nil && (otherBlogHost != nil || remoteIdentityUnclear)
    }
    /// Übernimmt Änderungen in einen geplanten/veröffentlichten Post – nur nach Bestätigung in der UI.
    func updateLive() { launch(.updateLive, step: .publishing, text: "Aktualisiere den Post…") }
    /// Veröffentlicht sofort (`nil`) oder plant – nur nach Bestätigung in der UI aufrufen.
    func publish(at date: Date?) { launch(.publish(date), step: .publishing, text: "Veröffentliche…") }
    func learnFromEdits() { launch(.learn, step: .learning, text: "Ich lerne aus deinen Korrekturen…") }

    func cancel() {
        task?.cancel()
    }

    /// Bricht ab und wartet, bis der Schritt wirklich beendet ist (z. B. vor dem Löschen).
    func cancelAndWait() async {
        guard let running = task else { return }
        running.cancel()
        await running.value
    }

    /// Wartet, bis kein Schritt mehr läuft – ohne abzubrechen (z. B. bevor Material gelöscht wird).
    func waitForIdle() async {
        while let running = task {
            await running.value
        }
    }

    /// Tauscht den aktuellen Text mit der gemerkten Fassung: erster Tipp = Rückgängig, zweiter = Wiederherstellen.
    func undo() {
        guard !isRunning, let previous = undoMarkdown else { return }
        let current = draft.markdown
        let currentAI = draft.aiMarkdown
        draft.markdown = previous
        // Ohne gemerkte KI-Fassung (z. B. nach Neustart) gilt der wiederhergestellte Text als Basis –
        // sonst hielte „Aus Korrekturen lernen“ Claudes alten Text für deine Änderungen.
        draft.aiMarkdown = undoAIMarkdown ?? previous
        if draft.phase == .outline || draft.phase == .briefing { draft.phase = .editing }
        draft.previousMarkdown = current
        undoAIMarkdown = currentAI
        isRedoAvailable.toggle()
        programmaticMarkdown = previous
    }

    /// Vom Editor aufrufen, sobald du selbst am Text getippt hast: Danach passt „Rückgängig“ nicht mehr
    /// (es würde deine Änderung verwerfen) und wird nicht mehr angeboten. Änderungen der Pipeline selbst
    /// und von `undo()` werden erkannt und ignoriert.
    func userDidEdit() {
        guard !isRunning, !draft.previousMarkdown.isEmpty else { return }
        if let programmaticMarkdown, programmaticMarkdown == draft.markdown { return }
        draft.previousMarkdown = ""
        undoAIMarkdown = nil
        isRedoAvailable = false
        programmaticMarkdown = nil
    }

    /// Gezielte Textänderung aus der Oberfläche (z. B. ein interner Link): wie eine Pipeline-Änderung,
    /// also mit „Rückgängig“.
    func applyEdit(_ markdown: String) {
        guard !isRunning, isDraftAlive, markdown != draft.markdown else { return }
        rememberForUndo(label: "Vor dem Verlinken")
        draft.markdown = markdown
        draft.updatedAt = .now
        programmaticMarkdown = markdown
    }

    /// Merkt sich die aktuelle Fassung für „Rückgängig“ (persistiert im Entwurf).
    /// `label`: Anlass im Versionsverlauf – ohne Angabe passend zum laufenden Schritt.
    private func rememberForUndo(label: String? = nil) {
        // Zusätzlich in den Versionsverlauf (lokal, siehe `DraftHistoryStore`).
        DraftHistoryStore.shared.record(draft.markdown, for: draft.id, kind: .own,
                                        label: label ?? Self.historyLabel(before: step))
        draft.previousMarkdown = draft.markdown
        undoAIMarkdown = draft.aiMarkdown
        isRedoAvailable = false
    }

    /// Ersetzt den Text durch eine Fassung aus dem Versionsverlauf. Der aktuelle Stand wird vorher gesichert
    /// und bleibt per „Rückgängig“ erreichbar.
    func restoreVersion(_ version: DraftVersion) {
        guard !isRunning, isDraftAlive, version.markdown != draft.markdown else { return }
        DraftHistoryStore.shared.record(draft.markdown, for: draft.id, kind: .own, label: "Vor dem Wiederherstellen")
        draft.previousMarkdown = draft.markdown
        undoAIMarkdown = draft.aiMarkdown
        isRedoAvailable = false
        draft.markdown = version.markdown
        // Eine frühere KI-Fassung ist wieder die Lern-Basis; bei deiner eigenen bleibt die bisherige.
        if version.kind == .ai { draft.aiMarkdown = version.markdown }
        if draft.phase == .outline || draft.phase == .briefing { draft.phase = .editing }
        programmaticMarkdown = version.markdown
        draft.updatedAt = .now
    }

    nonisolated static func historyLabel(before step: Step) -> String {
        switch step {
        case .writing: "Vor dem Neu-Schreiben"
        case .critiquing: "Vor dem Stil-Check"
        case .rewriting: "Vor dem Umschreiben"
        default: "Vor einer KI-Änderung"
        }
    }

    /// Sichert eine **vollständige** KI-Fassung im Verlauf. Abbrüche, Fehler und abgeschnittene Texte nie –
    /// die gelten nicht als „Claude hat geschrieben“.
    private func recordAIVersion(_ label: String) {
        guard isDraftAlive else { return }
        DraftHistoryStore.shared.record(draft.markdown, for: draft.id, kind: .ai, label: label)
    }

    // MARK: Ablauf

    private func launch(_ operation: Operation, step: Step, text: String) {
        guard !isRunning else { return }
        errorMessage = nil
        self.step = step
        progressText = text
        app.activePipeline = self
        // Eigener Client je Schritt: parallele Pipelines, Stil-Lernen oder Sprach-Aufräumen landen so
        // nicht auf der Rechnung dieses Entwurfs.
        let claude = app.makeClaudeClient()
        client = claude
        // Bildschirm an lassen, solange Claude arbeitet – gesperrt würde die Anfrage abreißen.
        KeepAwake.begin()
        task = Task { [weak self] in
            defer { KeepAwake.end() }
            guard let self else { return }
            do {
                try await self.perform(operation)
            } catch {
                if !isCancellation(error) { self.errorMessage = userMessage(for: error) }
            }
            let cost = await claude?.totalCostUSD ?? 0
            if self.isDraftAlive, cost > 0 {
                self.draft.costUSD += cost
            }
            self.finish()
        }
    }

    private func finish() {
        step = .idle
        progressText = ""
        task = nil
        client = nil
        if isDraftAlive {
            draft.updatedAt = .now
            programmaticMarkdown = draft.markdown
        }
        if app.activePipeline === self { app.activePipeline = nil }
    }

    private func perform(_ operation: Operation) async throws {
        switch operation {
        case .extract: try await runExtract()
        case .quickWrite: try await runQuickWrite()
        case .outline: try await runOutline()
        case .writeAll: try await runWriteAll()
        case .critique: try await runCritique(engine: engine())
        case .metadata: try await runMetadata(engine: engine())
        case .rewrite(let kind, let target): try await runRewrite(kind, target: target)
        case .push: try await runPush()
        case .detachAndPush:
            detachFromRemote()
            try await runPush()
        case .updateLive: try await runUpdateLive()
        case .publish(let date): try await runPublish(at: date)
        case .learn: try await runLearn()
        }
    }

    private func engine() throws -> StyleEngine {
        guard let client else { throw AppError.claudeMissing }
        return StyleEngine(client: client, author: app.authorProfile)
    }

    private var dossier: StyleDossier {
        guard let context = draft.modelContext else { return StyleDossier() }
        return StyleProfile.current(in: context).dossier ?? StyleDossier()
    }

    /// Lieblingsbeispiele zuerst, dann thematisch ähnliche Posts – höchstens drei.
    /// Die Ähnlichkeitssuche läuft abseits des Main Actors.
    private func examples(engine: StyleEngine) async -> [WPPost] {
        if let cachedExamples { return cachedExamples }
        let favoriteIDs = dossier.examplePostIDs
        let corpus = app.corpus
        let favorites = corpus.filter { favoriteIDs.contains($0.id) }
        let similar = await engine.similarPostsInBackground(to: draft.briefing, in: corpus, count: 3)
        var result: [WPPost] = []
        for post in favorites.prefix(2) + similar where !result.contains(where: { $0.id == post.id }) {
            result.append(post)
        }
        let chosen = Array(result.prefix(3))
        cachedExamples = chosen
        return chosen
    }

    /// `showsOutline == false`: Gliederung nur speichern, Phase bleibt (für „Ganz schreiben“).
    private func runOutline(showsOutline: Bool = true) async throws {
        // Schutz: Eine neue Gliederung gehört vor den Text – nie für geschriebene, geplante oder live Posts.
        guard isInBriefingStage || draft.phase == .outline && draft.wpPostID == nil else { throw AppError.notInBriefing }
        let engine = try engine()
        cachedExamples = nil   // neues Briefing → frische Beispiele
        let chosen = await examples(engine: engine)
        let outline = try await engine.outline(for: draft.briefing, attachments: draft.briefingAttachments,
                                               dossier: dossier, examples: chosen)
        try checkpoint()
        draft.outline = outline
        if draft.title.nonEmpty == nil { draft.title = outline.title }
        outlineGeneration += 1
        if showsOutline { draft.phase = .outline }
    }

    /// Gedanken → Briefing. Felder, die du währenddessen änderst, bleiben deine (siehe `Draft.apply(_:base:)`).
    private func runExtract() async throws {
        // Schutz: Sortieren überschreibt Briefing-Felder – nur vor der Gliederung.
        guard isInBriefingStage else { throw AppError.notInBriefing }
        let engine = try engine()
        // Alte Ideen ohne Gedanken: Vorbelegung übernehmen (Herkunftsfeld gilt als deins, wird nicht geleert).
        draft.adoptThoughtsSeedIfNeeded()
        let thoughts = draft.thoughts
        guard thoughts.nonEmpty != nil else { throw AppError.noThoughts }
        let snapshot = draft.briefing
        let existing = ThoughtsLogic.extractionBase(briefing: snapshot, thoughts: thoughts,
                                                    userSet: draft.userSetBriefingFields)
        let startedAt = Date.now
        let result = try await engine.extractBriefing(from: thoughts, existing: existing,
                                                      attachments: draft.briefingAttachments,
                                                      categories: app.categories.map(\.name))
        try checkpoint()
        draft.apply(result, base: snapshot, at: startedAt)
        // Während des Sortierens Dazugekommenes bleibt „unsortiert“ (thoughtsUpdatedAt > startedAt).
        if draft.phase == .idea { draft.phase = .briefing }
    }

    /// „Ganz schreiben“: Sortieren (falls nötig) → Gliederung im Hintergrund → Text. Bei Fehler/Abbruch bleiben
    /// Briefing und Gliederung erhalten; der alte Text ebenso (siehe `runWriteAll`).
    private func runQuickWrite() async throws {
        guard isInBriefingStage else { throw AppError.notInBriefing }
        if needsSortingBeforeWriting {
            step = .extracting
            progressText = Self.extractingText
            try await runExtract()
        } else if draft.phase == .idea {
            draft.phase = .briefing
        }
        try checkpoint()
        step = .outlining
        progressText = Self.outliningText
        try await runOutline(showsOutline: false)
        try checkpoint()
        step = .writing
        progressText = "Schreibt gerade…"
        try await runWriteAll()
    }

    private func runWriteAll() async throws {
        // Derselbe Schutz wie bei „Ganz schreiben“: nie über einen Text oder Post, der schon in WordPress liegt –
        // auch nicht über künftige Aufrufer von `writeDraft()`.
        guard isInBriefingStage else { throw AppError.notInBriefing }
        let engine = try engine()
        guard let outline = draft.outline else { throw AppError.noOutline }
        let chosen = await examples(engine: engine)
        try checkpoint()
        let stream = engine.writeDraft(for: draft.briefing, outline: outline, attachments: draft.briefingAttachments,
                                       dossier: dossier, examples: chosen)
        // Der bisherige Text bleibt stehen, bis der erste neue Text ankommt – scheitert der Start,
        // ist nichts verloren.
        let previousText = draft.markdown
        let previousPhase = draft.phase == .writing ? (previousText.nonEmpty != nil ? Phase.editing : .outline) : draft.phase
        // Für eine Ablehnung: alles so zurück, wie es vor dem Schreiben war – auch „Rückgängig“.
        let priorUndo = (markdown: draft.previousMarkdown, ai: undoAIMarkdown, isRedo: isRedoAvailable)
        draft.previousPhaseRaw = previousPhase.rawValue
        draft.writingDeviceID = DeviceIdentity.id
        draft.updatedAt = .now
        draft.phase = .writing

        func restoreBeforeWriting() {
            guard isDraftAlive else { return }
            draft.markdown = previousText
            draft.phase = previousPhase
            draft.previousMarkdown = priorUndo.markdown
            undoAIMarkdown = priorUndo.ai
            isRedoAvailable = priorUndo.isRedo
            draft.previousPhaseRaw = ""
            draft.writingDeviceID = nil
        }

        var text = ""
        var replaced = false
        var stopReason: String?
        let clock = ContinuousClock()
        var lastFlush = clock.now
        var lastHeartbeat = clock.now
        do {
            for try await event in stream {
                switch event {
                case .textDelta(let delta):
                    text += delta
                    let now = clock.now
                    if !replaced {
                        try checkpoint()
                        // Erst jetzt den alten Text ersetzen (und für „Rückgängig“ sichern).
                        if previousText.nonEmpty != nil { rememberForUndo() } else { draft.previousMarkdown = "" }
                        replaced = true
                        draft.markdown = text
                        lastFlush = now
                    } else if lastFlush.duration(to: now) > .milliseconds(100) {   // UI nicht bei jedem Token neu zeichnen
                        try checkpoint()
                        draft.markdown = text
                        lastFlush = now
                        // Lebenszeichen für andere Geräte: Wer schreibt, ist nicht hängengeblieben (siehe Start-Reparatur).
                        if lastHeartbeat.duration(to: now) > .seconds(10) {
                            draft.updatedAt = .now
                            lastHeartbeat = now
                        }
                    }
                case .stop(let reason):
                    stopReason = reason
                case .usage:
                    break   // Kosten zählt das Hauptbuch des ClaudeClient
                }
            }
            // Ein Abbruch beendet den Stream still (ohne Fehler) – hier ausdrücklich prüfen.
            try checkpoint()
        } catch {
            // Ablehnung: Ein Fragment davon taugt nicht als Text – alles wie vorher.
            if error.isRefusal || Self.isTitleOnly(text) {
                restoreBeforeWriting()
                throw error
            }
            // Sonst bleibt der angefangene Text stehen (der alte liegt in „Rückgängig“), gilt aber nicht als
            // KI-Fassung und wird klar als unvollständig gemeldet.
            if isDraftAlive { settleWriting(text: text, previousPhase: previousPhase, isComplete: false) }
            if isCancellation(error) { throw error }
            throw AppError.draftInterrupted(userMessage(for: error))
        }
        // Nur „# Titel“ (oder nichts) ist kein Text – der alte bleibt, auch wenn Claude regulär aufgehört hat.
        guard !Self.isTitleOnly(text) else {
            restoreBeforeWriting()
            throw KopfstimmeError.incomplete("Claude hat keinen Text geliefert.")
        }
        settleWriting(text: text, previousPhase: previousPhase)
        // Abgeschnitten: Text behalten, aber nicht als fertig behandeln (kein Stil-Check auf einem Torso).
        if stopReason == StopReason.maxTokens { throw AppError.draftTruncated }
        // Claudes Rohfassung – bleibt im Verlauf, auch wenn der Stil-Check sie gleich überarbeitet.
        recordAIVersion("Claude hat geschrieben")

        // Der Stil-Check ist eine Kür: Scheitert er, ist der Text trotzdem fertig – Metadaten kommen trotzdem.
        var styleCheckWarning: String?
        if SettingsKey.styleCheckEnabled {
            step = .critiquing
            progressText = "Stil-Check läuft…"
            do {
                try await runCritique(engine: engine, keepUndo: previousText.nonEmpty != nil)
            } catch let error where !isCancellation(error) {
                try checkpoint()
                styleCheckWarning = "Der Stil-Check hat nicht geklappt (\(userMessage(for: error))). Dein Text steht trotzdem – Titel, Tags & SEO hab ich ganz normal erstellt."
            }
        }
        step = .metadata
        progressText = "Titel, Tags & SEO…"
        try await runMetadata(engine: engine)
        if let styleCheckWarning { errorMessage = styleCheckWarning }
    }

    /// `isComplete == false`: abgebrochener Text – er wird nicht zur Lern-Basis (`aiMarkdown` bleibt leer),
    /// sonst hielte „Aus Korrekturen lernen“ das Fehlende für deine Kürzungen.
    private func settleWriting(text rawText: String, previousPhase: Phase, isComplete: Bool = true) {
        // Führende "# Titel"-Zeile gehört in den Titel, nicht in den Text.
        var text = rawText
        let trimmedText = rawText.trimmed
        if trimmedText.hasPrefix("# ") {
            let firstLine = trimmedText.prefix { $0 != "\n" }
            if draft.title.nonEmpty == nil || draft.title == draft.outline?.title {
                draft.title = String(firstLine.dropFirst(2)).trimmed
            }
            text = MarkdownTools.strippingLeadingTitle(rawText)
        }
        draft.markdown = text
        draft.aiMarkdown = isComplete ? text : ""
        draft.phase = text.trimmed.isEmpty ? .outline : Self.phaseWithText(wpPostID: draft.wpPostID, previous: previousPhase)
        draft.previousPhaseRaw = ""
        draft.writingDeviceID = nil
    }

    /// Leer oder nur eine `# Titel`-Zeile?
    nonisolated static func isTitleOnly(_ text: String) -> Bool {
        MarkdownTools.strippingLeadingTitle(text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Phase nach Neu-Schreiben oder Reparatur: Liegt der Post schon in WordPress, bleibt er dort (geplant/live
    /// bleibt geplant/live); sonst Feinschliff.
    nonisolated static func phaseWithText(wpPostID: Int?, previous: Phase?) -> Phase {
        guard wpPostID != nil else { return .editing }
        if let previous, previous.isLiveOrScheduled { return previous }
        return .inWordPress
    }

    /// `keepUndo`: Beim Neu-Schreiben liegt in „Rückgängig“ schon deine eigene Fassung – die darf die
    /// Stil-Überarbeitung nicht durch Claudes Rohfassung ersetzen.
    private func runCritique(engine: StyleEngine, keepUndo: Bool = false) async throws {
        guard draft.markdown.nonEmpty != nil else { throw AppError.emptyDraft }
        let result = try await engine.critiqueAndRevise(markdown: draft.markdown, briefing: draft.briefing,
                                                        attachments: draft.briefingAttachments, dossier: dossier)
        try checkpoint()
        draft.critique = result
        if let revised = result.revisedMarkdown.nonEmpty {
            if !keepUndo { rememberForUndo() }
            draft.markdown = revised
            // Neue KI-Fassung = neue Lern-Basis; sonst hielte das Lernen Claudes Änderungen für deine.
            draft.aiMarkdown = revised
            recordAIVersion("Nach dem Stil-Check")
        }
    }

    private func runMetadata(engine: StyleEngine) async throws {
        guard draft.markdown.nonEmpty != nil else { throw AppError.emptyDraft }
        let metadata = try await engine.metadata(for: draft.markdown, attachments: draft.briefingAttachments,
                                                 categories: app.categories.map(\.name))
        try checkpoint()
        draft.apply(metadata)
    }

    private func runRewrite(_ kind: QuickRewrite, target: RewriteTarget) async throws {
        let engine = try engine()
        let current = draft.markdown
        guard current.nonEmpty != nil else { throw AppError.emptyDraft }
        let passage: String
        let context: String
        switch target {
        case .whole:
            passage = current
            context = "Thema: \(draft.topic)"
        case .passage(let index, let text):
            guard MarkdownTools.paragraphRange(index: index, text: text, in: current) != nil else {
                throw AppError.passageNotFound
            }
            passage = text
            context = "Thema: \(draft.topic)\n\nGanzer Text:\n\(current)"
        }
        let result = try await engine.rewrite(passage: passage, instruction: kind.instruction,
                                              context: context, dossier: dossier)
        try checkpoint()
        guard let replacement = result.nonEmpty?.trimmed else { return }
        switch target {
        case .whole:
            rememberForUndo()
            draft.markdown = replacement
            draft.aiMarkdown = replacement
        case .passage(let index, let text):
            guard let range = MarkdownTools.paragraphRange(index: index, text: text, in: draft.markdown) else {
                throw AppError.passageNotFound
            }
            rememberForUndo()
            draft.markdown.replaceSubrange(range, with: replacement)
            // Dieselbe Stelle auch in der KI-Fassung ersetzen – so bleiben nur deine eigenen Änderungen übrig.
            let aiIndex = MarkdownTools.paragraphs(in: draft.aiMarkdown).firstIndex(of: text)
            if let aiIndex, let aiRange = MarkdownTools.paragraphRange(index: aiIndex, text: text, in: draft.aiMarkdown) {
                draft.aiMarkdown.replaceSubrange(aiRange, with: replacement)
            } else {
                draft.aiMarkdown = draft.markdown
            }
        }
        recordAIVersion("Umgeschrieben")
    }

    /// „Als Entwurf an WordPress“ – darf nie einen inzwischen veröffentlichten/geplanten Post zurückholen.
    private func runPush() async throws {
        var targetStatus: PostStatus = .draft
        // Anderer Blog als beim letzten Upload → abbrechen; neu anlegen nur per „Als neuen Post anlegen…“.
        try requireSameBlog()
        if let id = draft.wpPostID {
            guard let wordpress = app.wordpress else { throw AppError.wordpressMissing }
            progressText = "Prüfe den Stand in WordPress…"
            do {
                let remote = try await wordpress.fetchPost(id: id)
                try checkpoint()
                try confirmIdentity(of: remote)
                switch remote.status {
                case .publish, .future:
                    applyRemoteStatus(remote)
                    throw AppError.alreadyLive
                case .private:
                    throw AppError.remotePrivate
                case .pending:
                    // „Ausstehender Review“ bleibt ausstehend – nicht still zum Entwurf zurückstufen.
                    targetStatus = .pending
                case .draft:
                    break
                }
            } catch let error as KopfstimmeError where Self.isMissingPost(error) {
                // In WordPress gelöscht → upload legt ihn neu als Entwurf an.
            }
        }
        try await upload(status: targetStatus, date: nil)
    }

    /// Änderungen in einen geplanten/veröffentlichten Post übernehmen, ohne Status oder Datum zu verbiegen.
    private func runUpdateLive() async throws {
        try requireSameBlog()
        guard let id = draft.wpPostID else { throw AppError.postGone }
        guard let wordpress = app.wordpress else { throw AppError.wordpressMissing }
        progressText = "Prüfe den Stand in WordPress…"
        let remote: WPPost
        do {
            remote = try await wordpress.fetchPost(id: id)
        } catch let error as KopfstimmeError where Self.isMissingPost(error) {
            try checkpoint()
            resetAfterRemoteDeletion()
            throw AppError.postGone
        }
        try checkpoint()
        try confirmIdentity(of: remote)
        switch remote.status {
        case .future:
            // Noch nicht erschienen → Newsletter/Mastodon-Wahl darf sich noch ändern.
            try await upload(status: .future, date: remote.date ?? draft.scheduledAt)
        case .publish:
            try await upload(status: .publish, date: nil, distribute: false)   // Datum bleibt, wie es ist
        case .draft, .pending, .private:
            applyRemoteStatus(remote)
            throw AppError.noLongerLive
        }
    }

    private func runPublish(at date: Date?) async throws {
        if let date {
            guard date > Date.now.addingTimeInterval(120) else { throw AppError.scheduleTooSoon }
        }
        // Nie in einem anderen Blog veröffentlichen.
        try requireSameBlog()
        // Wie beim Entwurf-Upload erst den Stand in WordPress prüfen.
        if let id = draft.wpPostID {
            guard let wordpress = app.wordpress else { throw AppError.wordpressMissing }
            progressText = "Prüfe den Stand in WordPress…"
            let remote: WPPost
            do {
                remote = try await wordpress.fetchPost(id: id)
            } catch let error as KopfstimmeError where Self.isMissingPost(error) {
                // Gelöscht: nie direkt live neu anlegen – zurück zum Entwurf, du entscheidest neu.
                try checkpoint()
                resetAfterRemoteDeletion()
                throw AppError.postGone
            }
            try checkpoint()
            try confirmIdentity(of: remote)
            switch remote.status {
            case .publish:
                applyRemoteStatus(remote)
                throw AppError.alreadyLive
            case .future:
                // Umplanen/Jetzt veröffentlichen ist ok, wenn du ihn hier auch als geplant gesehen hast.
                guard draft.phase == .scheduled else {
                    applyRemoteStatus(remote)
                    throw AppError.alreadyLive
                }
            case .private:
                throw AppError.remotePrivate
            case .draft, .pending:
                break
            }
        }
        progressText = "Veröffentliche…"
        if let date {
            try await upload(status: .future, date: date)
        } else {
            // Datum explizit auf jetzt (minus Puffer für Uhrabweichungen) – sonst bliebe ein geplanter Post geplant.
            try await upload(status: .publish, date: Date.now.addingTimeInterval(-60))
        }
    }

    /// Phase und Planungsdatum an den tatsächlichen Status in WordPress anpassen.
    private func applyRemoteStatus(_ post: WPPost, requestedDate: Date? = nil) {
        guard isDraftAlive else { return }
        switch post.status {
        case .publish:
            draft.phase = .published
            // Erscheinungsdatum merken – sonst wanderte der „Live“-Eintrag im Plan mit jeder Bearbeitung.
            draft.scheduledAt = post.date ?? .now
        case .future:
            draft.phase = .scheduled
            draft.scheduledAt = post.date ?? requestedDate ?? draft.scheduledAt
        case .draft, .pending, .private:
            draft.phase = .inWordPress
            draft.scheduledAt = nil
        }
    }

    /// Gehört der verknüpfte Post zu einem anderen als dem verbundenen Blog? Dann nichts anfassen, nichts löschen –
    /// abbrechen. Weiter geht's nur, wenn du den alten Blog wieder verbindest oder „Als neuen Post anlegen…“ wählst.
    private func requireSameBlog() throws {
        guard let host = otherBlogHost else { return }
        throw AppError.blogChanged(host)
    }

    /// Altbestand ohne Blog-Vermerk: Passt der Post in WordPress (Link, Slug oder Titel) zum Entwurf, wird er dem
    /// verbundenen Blog zugeordnet. Sonst abbrechen – die ID könnte einen fremden Post im neuen Blog meinen.
    private func confirmIdentity(of remote: WPPost) throws {
        guard isDraftAlive, draft.wpSiteHost == nil else { return }
        let matches = PostIdentity.matches(
            remoteTitle: remote.title, remoteLink: remote.link,
            localTitles: [draft.title, draft.wpCreateTitle, draft.displayTitle],
            localLink: draft.wpLink, localSlug: draft.slug)
        guard matches else {
            remoteIdentityUnclear = true
            throw AppError.blogChanged(nil)
        }
        remoteIdentityUnclear = false
        adoptSiteHostIfUnknown()
    }

    /// Für „Als neuen Post anlegen“: Verknüpfung zum alten Post und Medien-Caches lösen (lokal, nichts in WordPress).
    private func detachFromRemote() {
        guard isDraftAlive else { return }
        draft.wpPostID = nil
        draft.wpLink = nil
        draft.wpCreatePending = false
        draft.wpCreateSlug = ""
        draft.wpCreateTitle = ""
        draft.wpCreateStartedAt = nil
        draft.scheduledAt = nil
        if draft.phase == .inWordPress || draft.phase.isLiveOrScheduled { draft.phase = .editing }
        for attachment in draft.attachments ?? [] { attachment.clearMediaCache() }
        draft.wpSiteHost = nil
        remoteIdentityUnclear = false
        try? draft.modelContext?.save()
    }

    /// Altbestand ohne Blog-Vermerk: nach erfolgreichem Abgleich/Upload dem verbundenen Blog zuordnen.
    private func adoptSiteHostIfUnknown() {
        guard isDraftAlive, draft.wpSiteHost == nil, let host = app.currentSiteHost else { return }
        draft.wpSiteHost = host
    }

    /// Der Post wurde in WordPress gelöscht – zurück zum lokalen Entwurf.
    private func resetAfterRemoteDeletion() {
        guard isDraftAlive else { return }
        draft.wpPostID = nil
        draft.wpLink = nil
        draft.scheduledAt = nil
        draft.phase = draft.markdown.nonEmpty != nil ? .editing : (draft.outline != nil ? .outline : .briefing)
    }

    /// 404/410 oder `rest_post_invalid_id`: Den Post gibt es in WordPress nicht mehr.
    nonisolated static func isMissingPost(_ error: KopfstimmeError) -> Bool {
        switch error {
        case .http(let status, _): status == 404 || status == 410
        case .wordpress(let code, _): code == "rest_post_invalid_id"
        default: false
        }
    }

    private func runLearn() async throws {
        let engine = try engine()
        guard draft.hasUserEdits else { throw AppError.nothingToLearn }
        let notes = try await engine.learnings(original: draft.aiMarkdown, edited: draft.markdown, dossier: dossier)
        try checkpoint()
        guard let context = draft.modelContext else { return }
        let profile = StyleProfile.current(in: context)
        var updated = profile.dossier ?? StyleDossier()
        let fresh = notes.filter { !updated.learnings.contains($0) }
        updated.learnings.append(contentsOf: fresh)
        updated.version += 1
        updated.updatedAt = .now
        profile.dossier = updated
        draft.aiMarkdown = draft.markdown
        lastLearnings = fresh
    }
}

// MARK: - WordPress-Upload

extension DraftPipeline {
    /// Lädt Fotos hoch (mit Cache), baut Gutenberg-Blöcke und legt den Post an bzw. aktualisiert ihn.
    /// Die Phase ergibt sich aus dem Status, den WordPress zurückmeldet.
    ///
    /// Schutz vor Duplikaten:
    /// - Jeder Foto-Upload läuft in einer eigenen, nicht abbrechbaren Task; das Ergebnis wird sofort gespeichert.
    /// - Neue Posts werden immer erst als Entwurf angelegt (nie direkt live), Status/Datum folgen per Update.
    /// - Vor dem Anlegen wird vermerkt, dass ein Anlegen läuft. Kam die Antwort nie an (Timeout), sucht der
    ///   nächste Versuch erst nach dem Post (Slug, sonst Titel), bevor er neu anlegt.
    @discardableResult
    private func upload(status: PostStatus, date: Date?, distribute: Bool = true) async throws -> WPPost {
        guard let wordpress = app.wordpress else { throw AppError.wordpressMissing }
        guard draft.markdown.nonEmpty != nil else { throw AppError.emptyDraft }
        try requireSameBlog()

        var media: [String: WPMedia] = [:]
        let images = draft.sortedAttachments.filter { $0.kind == .image }
        // Vorab: Fehlt einem Foto sowohl der Inhalt (noch in iCloud) als auch eine hochgeladene Fassung,
        // schicken wir lieber gar nichts – sonst fehlte es still im Post.
        for (index, attachment) in images.enumerated() where attachment.cachedMedia == nil && attachment.data == nil {
            throw AppError.imageNotSynced(index + 1)
        }
        // Ab hier entsteht (Medien, Post) etwas im verbundenen Blog.
        if draft.wpSiteHost == nil { draft.wpSiteHost = app.currentSiteHost }
        let base = draft.slug.nonEmpty ?? "kopfstimme"
        let markdown = draft.markdown
        for (index, attachment) in images.enumerated() {
            let altText = attachment.effectiveAltText(markdown: markdown)
            let caption = attachment.caption.nonEmpty?.trimmed
            if let cached = attachment.cachedMedia {
                media[attachment.id] = cached
                // Schon hochgeladen: Alt-Text/Bildunterschrift können sich seitdem geändert haben → nachziehen.
                // Nur nach Kräften – scheitert das, geht der Post trotzdem raus.
                if altText != nil || caption != nil {
                    progressText = "Aktualisiere Foto \(index + 1) von \(images.count)…"
                    _ = try? await wordpress.updateMediaDetails(id: cached.id, altText: altText, caption: caption)
                    try checkpoint()
                }
                continue
            }
            guard let data = attachment.data else { throw AppError.imageNotSynced(index + 1) }
            progressText = "Lade Foto \(index + 1) von \(images.count) hoch…"
            let filename = attachment.uploadFilename(base: base, index: index)
            let mimeType = attachment.mediaType
            // Nicht abbrechbar: Sonst landet das Foto in WordPress, ohne dass wir die ID kennen → Duplikat.
            let uploadTask = Task { () async throws -> WPMedia in
                try await wordpress.uploadMediaFile(data: data, filename: filename, mimeType: mimeType)
            }
            let uploaded = try await uploadTask.value
            if attachment.modelContext != nil && !attachment.isDeleted {
                attachment.store(uploaded)
                try? attachment.modelContext?.save()
            }
            media[attachment.id] = uploaded
            // Alt-Text und Bildunterschrift nur nach Kräften – ein Fehler hier darf keinen Neu-Upload auslösen.
            _ = try? await wordpress.updateMediaDetails(id: uploaded.id, altText: altText, caption: caption)
            try checkpoint()
        }

        progressText = "Schicke den Text an WordPress…"
        let content = Gutenberg.blocks(fromMarkdown: MarkdownTools.strippingLeadingTitle(draft.markdown), media: media)
        var categoryIDs: [Int] = []
        if let category = draft.category?.nonEmpty {
            categoryIDs = try await wordpress.ensureCategoryIDs(names: [category])
        }
        var tagIDs: [Int] = []
        let tagNames = draft.tags
        if !tagNames.isEmpty {
            tagIDs = try await wordpress.ensureTagIDs(names: tagNames)
        }

        // Nur Felder, die der Blog per REST registriert hat – unbekannte verwirft WordPress kommentarlos.
        var meta: [String: JSONValue] = [:]
        var features = app.siteFeatures
        if features == nil { features = await app.refreshSiteFeatures() }
        if let features {
            meta = features.seoMeta(title: draft.seoTitle.nonEmpty, description: draft.metaDescription.nonEmpty)
            // Newsletter/Mastodon nur, solange der Post noch nicht live war: Die Mail geht einmal beim Erscheinen raus.
            if distribute {
                meta.merge(features.distributionMeta(PublishOptionsStore.options(for: draft.id))) { _, new in new }
            }
        }

        // Lief ein früheres Anlegen ins Leere? Dann erst nach dem verwaisten Post suchen.
        if draft.wpPostID == nil, draft.wpCreatePending {
            progressText = "Prüfe, ob der Post schon in WordPress liegt…"
            if let orphan = try await findOrphanedPost(wordpress) {
                try checkpoint()
                draft.wpPostID = orphan.id
                draft.wpLink = orphan.link?.absoluteString
            }
            draft.wpCreatePending = false
        }

        let existingID = draft.wpPostID
        let newSlug = draft.slug.nonEmpty
        // Slug nur beim Anlegen – die URL eines bestehenden (evtl. schon verlinkten) Posts ändern wir nie.
        let payload = PostPayload(
            title: draft.displayTitle, content: content, excerpt: draft.excerpt.nonEmpty,
            status: status, date: date, slug: existingID == nil ? newSlug : nil,
            categories: categoryIDs, tags: tagIDs,
            // `images` ist nach `order` sortiert (`sortedAttachments`) → das erste Bild ist das Beitragsbild.
            featuredMedia: images.first.flatMap { media[$0.id]?.id }, meta: meta)

        try checkpoint()
        var post: WPPost
        if let existingID {
            // Eigene Task, die ein Abbruch nicht trifft (der Schreibvorgang soll sauber zu Ende laufen).
            let request = Task { () async throws -> WPPost in
                try await wordpress.updatePost(id: existingID, payload)
            }
            do {
                post = try await request.value
            } catch let error as KopfstimmeError where DraftPipeline.isMissingPost(error) {
                // In WordPress gelöscht: nur als Entwurf still neu anlegen, nie direkt live.
                guard status == .draft || status == .pending else {
                    resetAfterRemoteDeletion()
                    throw AppError.postGone
                }
                var fresh = payload
                fresh.slug = newSlug
                draft.wpPostID = nil
                post = try await createAsDraft(fresh, wordpress: wordpress)
                if status == .pending { post = try await updateStatus(of: post.id, to: payload, wordpress: wordpress) }
            }
        } else {
            post = try await createAsDraft(payload, wordpress: wordpress)
            if status != .draft, Task.isCancelled || !isDraftAlive {
                // Stopp nach dem Anlegen: Der Post bleibt Entwurf in WordPress – nie trotzdem live.
                if isDraftAlive {
                    draft.wpPostID = post.id
                    draft.wpLink = post.link?.absoluteString
                    applyRemoteStatus(post)
                }
                throw CancellationError()
            }
            if status != .draft {
                // Erst jetzt live/geplant/ausstehend – der Post ist sicher gespeichert.
                progressText = status == .publish ? "Veröffentliche…" : "Setze den Status…"
                var update = payload
                update.slug = nil
                post = try await updateStatus(of: post.id, to: update, wordpress: wordpress)
            }
        }
        guard isDraftAlive else { return post }
        draft.wpPostID = post.id
        draft.wpLink = post.link?.absoluteString
        adoptSiteHostIfUnknown()
        applyRemoteStatus(post, requestedDate: date)
        return post
    }

    /// Legt den Post immer als Entwurf an und merkt sich vorher (persistiert), dass ein Anlegen läuft.
    private func createAsDraft(_ payload: PostPayload, wordpress: WordPressClient) async throws -> WPPost {
        var draftPayload = payload
        draftPayload.status = .draft
        draftPayload.date = nil
        draft.wpCreatePending = true
        draft.wpCreateSlug = payload.slug ?? ""
        draft.wpCreateTitle = payload.title
        draft.wpCreateStartedAt = .now
        if draft.wpSiteHost == nil { draft.wpSiteHost = app.currentSiteHost }
        try? draft.modelContext?.save()

        let request = Task { () async throws -> WPPost in
            try await wordpress.createPost(draftPayload)
        }
        let post: WPPost
        do {
            post = try await request.value
        } catch {
            // Eine klare Ablehnung (HTTP-/WordPress-Fehler) heißt: nichts angelegt. Nur bei Netz-Fehlern
            // (Timeout, Verbindung weg) könnte der Post trotzdem existieren → Marker bleibt stehen.
            if Self.definitelyNotCreated(error), isDraftAlive { draft.wpCreatePending = false }
            throw error
        }
        if isDraftAlive {
            draft.wpPostID = post.id
            draft.wpLink = post.link?.absoluteString
            draft.wpCreatePending = false
            try? draft.modelContext?.save()
        }
        return post
    }

    private func updateStatus(of id: Int, to payload: PostPayload, wordpress: WordPressClient) async throws -> WPPost {
        let request = Task { () async throws -> WPPost in
            try await wordpress.updatePost(id: id, payload)
        }
        return try await request.value
    }

    /// Sucht einen Post, den ein früherer, ins Leere gelaufener Anlege-Versuch erzeugt haben könnte.
    private func findOrphanedPost(_ wordpress: WordPressClient) async throws -> WPPost? {
        let title = draft.wpCreateTitle.nonEmpty ?? draft.displayTitle
        func sameTitle(_ post: WPPost) -> Bool {
            post.title.trimmed.compare(title.trimmed, options: [.caseInsensitive]) == .orderedSame
        }
        let editable: Set<PostStatus> = [.draft, .pending]
        if let slug = draft.wpCreateSlug.nonEmpty {
            let bySlug = try await wordpress.findPosts(slug: slug)
            if let match = bySlug.first(where: { editable.contains($0.status) && sameTitle($0) }) {
                return match
            }
        }
        let started = (draft.wpCreateStartedAt ?? .distantPast).addingTimeInterval(-15 * 60)
        let byTitle = try await wordpress.searchDrafts(title)
        return byTitle.first { post in
            sameTitle(post) && (post.date.map { $0 >= started } ?? true)
        }
    }

    /// HTTP-/WordPress-Fehler = Server hat geantwortet und abgelehnt → sicher nichts angelegt.
    nonisolated static func definitelyNotCreated(_ error: any Error) -> Bool {
        guard let kit = error as? KopfstimmeError else { return false }
        switch kit {
        case .http(let status, _): return (400..<500).contains(status)
        case .wordpress, .missingCredentials, .invalidURL: return true
        default: return false
        }
    }
}

private extension Error {
    /// Claude hat die Anfrage abgelehnt (`stop_reason` "refusal").
    var isRefusal: Bool {
        if case .refusal? = self as? KopfstimmeError { return true }
        return false
    }
}
