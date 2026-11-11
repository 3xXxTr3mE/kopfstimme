import Foundation
import Observation
import SwiftData
import KopfstimmeKit

/// Zustandsmaschine für einen Entwurf: Gliederung → Schreiben (Streaming) → Stil-Check → Metadaten → WordPress.
/// Immer nur ein Schritt gleichzeitig; jeder Schritt lässt sich abbrechen.
@Observable @MainActor
final class DraftPipeline {
    enum Step: Equatable {
        case idle, outlining, writing, critiquing, metadata, rewriting, uploading, publishing, learning
    }

    /// Was beim Umschreiben ersetzt wird.
    enum RewriteTarget: Equatable, Sendable {
        case whole
        case passage(String)
    }

    private enum Operation: Sendable {
        case outline, writeAll, critique, metadata, push, updateLive, learn
        case rewrite(QuickRewrite, RewriteTarget)
        case publish(Date?)
    }

    let draft: Draft
    private unowned let app: AppModel
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Dieselben Beispiele für Gliederung und Text – teilt sich so den Prompt-Cache.
    @ObservationIgnored private var cachedExamples: [WPPost]?

    private(set) var step: Step = .idle
    private(set) var progressText = ""
    var errorMessage: String?
    /// Vorherige Fassung für „Rückgängig“ nach Stil-Check oder Umschreiben.
    private(set) var undoMarkdown: String?
    /// Passende KI-Fassung zu `undoMarkdown`, damit das Lernen nach „Rückgängig“ stimmt.
    @ObservationIgnored private var undoAIMarkdown: String?
    /// Zählt neue Gliederungen hoch, damit der Editor seinen lokalen Stand verwirft.
    private(set) var outlineGeneration = 0
    private(set) var lastLearnings: [String] = []

    var isRunning: Bool { step != .idle }
    var isWriting: Bool { step == .writing }
    /// Stil-Check und Umschreiben ersetzen den Text – solange ist der Editor gesperrt.
    var locksText: Bool { step == .critiquing || step == .rewriting }

    init(draft: Draft, app: AppModel) {
        self.draft = draft
        self.app = app
        // App wurde mitten im Schreiben beendet → nicht in „Schreibt…“ hängen bleiben.
        if draft.phase == .writing {
            draft.phase = draft.markdown.nonEmpty != nil ? .editing : .outline
        }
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

    func makeOutline() { launch(.outline, step: .outlining, text: "Ich sortiere deine Gedanken…") }
    func writeDraft() { launch(.writeAll, step: .writing, text: "Schreibt gerade…") }
    func critique() { launch(.critique, step: .critiquing, text: "Stil-Check läuft…") }
    func generateMetadata() { launch(.metadata, step: .metadata, text: "Titel, Tags & SEO…") }
    func rewrite(_ kind: QuickRewrite, target: RewriteTarget) {
        launch(.rewrite(kind, target), step: .rewriting, text: "Schreibe um: \(kind.label)…")
    }
    /// Legt den Post als **Entwurf** an bzw. aktualisiert ihn. Nie für Live-Posts.
    func pushDraft() { launch(.push, step: .uploading, text: "Ab nach WordPress…") }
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

    func undo() {
        guard let previous = undoMarkdown else { return }
        draft.markdown = previous
        if let previousAI = undoAIMarkdown { draft.aiMarkdown = previousAI }
        undoMarkdown = nil
        undoAIMarkdown = nil
    }

    /// Merkt sich die aktuelle Fassung für „Rückgängig“.
    private func rememberForUndo() {
        undoMarkdown = draft.markdown
        undoAIMarkdown = draft.aiMarkdown
    }

    // MARK: Ablauf

    private func launch(_ operation: Operation, step: Step, text: String) {
        guard !isRunning else { return }
        errorMessage = nil
        self.step = step
        progressText = text
        app.activePipeline = self
        let claude = app.claude
        task = Task { [weak self] in
            guard let self else { return }
            // Kosten: Differenz im Hauptbuch des Clients vor/nach dem Schritt (send, sendJSON und stream).
            let costBefore = await claude?.totalCostUSD ?? 0
            do {
                try await self.perform(operation)
            } catch {
                if !isCancellation(error) { self.errorMessage = userMessage(for: error) }
            }
            let costAfter = await claude?.totalCostUSD ?? 0
            if self.isDraftAlive, costAfter > costBefore {
                self.draft.costUSD += costAfter - costBefore
            }
            self.finish()
        }
    }

    private func finish() {
        step = .idle
        progressText = ""
        task = nil
        if isDraftAlive { draft.updatedAt = .now }
        if app.activePipeline === self { app.activePipeline = nil }
    }

    private func perform(_ operation: Operation) async throws {
        switch operation {
        case .outline: try await runOutline()
        case .writeAll: try await runWriteAll()
        case .critique: try await runCritique(engine: engine())
        case .metadata: try await runMetadata(engine: engine())
        case .rewrite(let kind, let target): try await runRewrite(kind, target: target)
        case .push: try await runPush()
        case .updateLive: try await runUpdateLive()
        case .publish(let date): try await runPublish(at: date)
        case .learn: try await runLearn()
        }
    }

    private func engine() throws -> StyleEngine {
        guard let engine = app.styleEngine else { throw AppError.claudeMissing }
        return engine
    }

    private var dossier: StyleDossier {
        guard let context = draft.modelContext else { return StyleDossier() }
        return StyleProfile.current(in: context).dossier ?? StyleDossier()
    }

    /// Lieblingsbeispiele zuerst, dann thematisch ähnliche Posts – höchstens drei.
    private func examples(engine: StyleEngine) -> [WPPost] {
        if let cachedExamples { return cachedExamples }
        let favoriteIDs = dossier.examplePostIDs
        let favorites = app.corpus.filter { favoriteIDs.contains($0.id) }
        let similar = engine.similarPosts(to: draft.briefing, in: app.corpus, count: 3)
        var result: [WPPost] = []
        for post in favorites.prefix(2) + similar where !result.contains(where: { $0.id == post.id }) {
            result.append(post)
        }
        let chosen = Array(result.prefix(3))
        cachedExamples = chosen
        return chosen
    }

    private func runOutline() async throws {
        let engine = try engine()
        cachedExamples = nil   // neues Briefing → frische Beispiele
        let outline = try await engine.outline(for: draft.briefing, attachments: draft.briefingAttachments,
                                               dossier: dossier, examples: examples(engine: engine))
        try checkpoint()
        draft.outline = outline
        if draft.title.nonEmpty == nil { draft.title = outline.title }
        outlineGeneration += 1
        draft.phase = .outline
    }

    private func runWriteAll() async throws {
        let engine = try engine()
        guard let outline = draft.outline else { throw AppError.noOutline }
        let stream = engine.writeDraft(for: draft.briefing, outline: outline, attachments: draft.briefingAttachments,
                                       dossier: dossier, examples: examples(engine: engine))
        if draft.markdown.nonEmpty != nil { rememberForUndo() }
        draft.phase = .writing
        draft.markdown = ""

        var text = ""
        let clock = ContinuousClock()
        var lastFlush = clock.now
        do {
            for try await event in stream {
                switch event {
                case .textDelta(let delta):
                    text += delta
                    let now = clock.now
                    if lastFlush.duration(to: now) > .milliseconds(100) {   // UI nicht bei jedem Token neu zeichnen
                        try checkpoint()
                        draft.markdown = text
                        lastFlush = now
                    }
                case .usage, .stop:
                    break   // Kosten zählt das Hauptbuch des ClaudeClient
                }
            }
        } catch {
            if isDraftAlive { settleWriting(text: text) }
            throw error
        }
        try checkpoint()
        settleWriting(text: text)

        if SettingsKey.styleCheckEnabled {
            step = .critiquing
            progressText = "Stil-Check läuft…"
            try await runCritique(engine: engine)
        }
        step = .metadata
        progressText = "Titel, Tags & SEO…"
        try await runMetadata(engine: engine)
    }

    private func settleWriting(text rawText: String) {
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
        draft.aiMarkdown = text
        draft.phase = text.trimmed.isEmpty ? .outline : .editing
    }

    private func runCritique(engine: StyleEngine) async throws {
        guard draft.markdown.nonEmpty != nil else { throw AppError.emptyDraft }
        let result = try await engine.critiqueAndRevise(markdown: draft.markdown, briefing: draft.briefing,
                                                        attachments: draft.briefingAttachments, dossier: dossier)
        try checkpoint()
        draft.critique = result
        if let revised = result.revisedMarkdown.nonEmpty {
            rememberForUndo()
            draft.markdown = revised
            // Neue KI-Fassung = neue Lern-Basis; sonst hielte das Lernen Claudes Änderungen für deine.
            draft.aiMarkdown = revised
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
        case .passage(let text):
            guard current.contains(text) else { throw AppError.passageNotFound }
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
        case .passage(let text):
            guard let range = draft.markdown.range(of: text) else { throw AppError.passageNotFound }
            rememberForUndo()
            draft.markdown.replaceSubrange(range, with: replacement)
            // Dieselbe Stelle auch in der KI-Fassung ersetzen – so bleiben nur deine eigenen Änderungen übrig.
            if let aiRange = draft.aiMarkdown.range(of: text) {
                draft.aiMarkdown.replaceSubrange(aiRange, with: replacement)
            } else {
                draft.aiMarkdown = draft.markdown
            }
        }
    }

    /// „Als Entwurf an WordPress“ – darf nie einen inzwischen veröffentlichten/geplanten Post zurückholen.
    private func runPush() async throws {
        if let id = draft.wpPostID {
            guard let wordpress = app.wordpress else { throw AppError.wordpressMissing }
            progressText = "Prüfe den Stand in WordPress…"
            do {
                let remote = try await wordpress.fetchPost(id: id)
                try checkpoint()
                switch remote.status {
                case .publish, .future:
                    applyRemoteStatus(remote)
                    throw AppError.alreadyLive
                case .private:
                    throw AppError.remotePrivate
                case .draft, .pending:
                    break
                }
            } catch let error as KopfstimmeError where Self.isMissingPost(error) {
                // In WordPress gelöscht → upload legt ihn neu als Entwurf an.
            }
        }
        try await upload(status: .draft, date: nil)
    }

    /// Änderungen in einen geplanten/veröffentlichten Post übernehmen, ohne Status oder Datum zu verbiegen.
    private func runUpdateLive() async throws {
        guard let id = draft.wpPostID else { throw AppError.postGone }
        guard let wordpress = app.wordpress else { throw AppError.wordpressMissing }
        progressText = "Prüfe den Stand in WordPress…"
        let remote: WPPost
        do {
            remote = try await wordpress.fetchPost(id: id)
        } catch let error as KopfstimmeError where Self.isMissingPost(error) {
            resetAfterRemoteDeletion()
            throw AppError.postGone
        }
        try checkpoint()
        switch remote.status {
        case .future:
            try await upload(status: .future, date: remote.date ?? draft.scheduledAt)
        case .publish:
            try await upload(status: .publish, date: nil)   // Datum bleibt, wie es ist
        case .draft, .pending, .private:
            applyRemoteStatus(remote)
            throw AppError.noLongerLive
        }
    }

    private func runPublish(at date: Date?) async throws {
        if let date {
            guard date > Date.now.addingTimeInterval(120) else { throw AppError.scheduleTooSoon }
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
            draft.scheduledAt = nil
        case .future:
            draft.phase = .scheduled
            draft.scheduledAt = post.date ?? requestedDate ?? draft.scheduledAt
        case .draft, .pending, .private:
            draft.phase = .inWordPress
            draft.scheduledAt = nil
        }
    }

    /// Der Post wurde in WordPress gelöscht – zurück zum lokalen Entwurf.
    private func resetAfterRemoteDeletion() {
        guard isDraftAlive else { return }
        draft.wpPostID = nil
        draft.wpLink = nil
        draft.scheduledAt = nil
        draft.phase = .editing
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
    @discardableResult
    private func upload(status: PostStatus, date: Date?) async throws -> WPPost {
        guard let wordpress = app.wordpress else { throw AppError.wordpressMissing }
        guard draft.markdown.nonEmpty != nil else { throw AppError.emptyDraft }

        var media: [String: WPMedia] = [:]
        let images = draft.sortedAttachments.filter { $0.kind == .image }
        let base = draft.slug.nonEmpty ?? "kopfstimme"
        for (index, attachment) in images.enumerated() {
            if let cached = attachment.cachedMedia {
                media[attachment.id] = cached
                continue
            }
            guard let data = attachment.data else { continue }
            progressText = "Lade Foto \(index + 1) von \(images.count) hoch…"
            let uploaded = try await wordpress.uploadMedia(
                data: data, filename: attachment.uploadFilename(base: base, index: index),
                mimeType: attachment.mediaType, altText: attachment.altText.nonEmpty,
                caption: attachment.caption.nonEmpty)
            if attachment.modelContext != nil && !attachment.isDeleted { attachment.store(uploaded) }
            media[attachment.id] = uploaded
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

        var meta: [String: String] = [:]
        if SettingsKey.sendSEOEnabled {
            if let seoTitle = draft.seoTitle.nonEmpty {
                meta["_yoast_wpseo_title"] = seoTitle
                meta["rank_math_title"] = seoTitle
            }
            if let description = draft.metaDescription.nonEmpty {
                meta["_yoast_wpseo_metadesc"] = description
                meta["rank_math_description"] = description
            }
        }

        let existingID = draft.wpPostID
        let newSlug = draft.slug.nonEmpty
        // Slug nur beim Anlegen – die URL eines bestehenden (evtl. schon verlinkten) Posts ändern wir nie.
        let payload = PostPayload(
            title: draft.displayTitle, content: content, excerpt: draft.excerpt.nonEmpty,
            status: status, date: date, slug: existingID == nil ? newSlug : nil,
            categories: categoryIDs, tags: tagIDs,
            featuredMedia: images.first.flatMap { media[$0.id]?.id }, meta: meta)

        try checkpoint()
        // Der letzte Schritt läuft in einer eigenen Task, die ein Abbruch nicht trifft:
        // Sonst könnte WordPress den Post anlegen, ohne dass wir die ID speichern → Duplikat beim nächsten Mal.
        let request = Task { () async throws -> WPPost in
            guard let existingID else { return try await wordpress.createPost(payload) }
            do {
                return try await wordpress.updatePost(id: existingID, payload)
            } catch let error as KopfstimmeError where DraftPipeline.isMissingPost(error) {
                // In WordPress gelöscht: nur als Entwurf still neu anlegen, nie direkt live.
                guard status == .draft else { throw AppError.postGone }
                var fresh = payload
                fresh.slug = newSlug
                return try await wordpress.createPost(fresh)
            }
        }
        let post: WPPost
        do {
            post = try await request.value
        } catch AppError.postGone {
            resetAfterRemoteDeletion()
            throw AppError.postGone
        }
        guard isDraftAlive else { return post }
        draft.wpPostID = post.id
        draft.wpLink = post.link?.absoluteString
        applyRemoteStatus(post, requestedDate: date)
        return post
    }
}
