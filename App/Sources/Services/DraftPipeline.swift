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
    /// Zählt neue Gliederungen hoch, damit der Editor seinen lokalen Stand verwirft.
    private(set) var outlineGeneration = 0
    private(set) var lastLearnings: [String] = []

    var isRunning: Bool { step != .idle }
    var isWriting: Bool { step == .writing }

    init(draft: Draft, app: AppModel) {
        self.draft = draft
        self.app = app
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

    func undo() {
        guard let previous = undoMarkdown else { return }
        draft.markdown = previous
        undoMarkdown = nil
    }

    // MARK: Ablauf

    private func launch(_ operation: Operation, step: Step, text: String) {
        guard !isRunning else { return }
        errorMessage = nil
        self.step = step
        progressText = text
        app.activePipeline = self
        task = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.perform(operation)
            } catch {
                if !isCancellation(error) { self.errorMessage = userMessage(for: error) }
            }
            self.finish()
        }
    }

    private func finish() {
        step = .idle
        progressText = ""
        task = nil
        draft.updatedAt = .now
        if app.activePipeline === self { app.activePipeline = nil }
    }

    private func perform(_ operation: Operation) async throws {
        switch operation {
        case .outline: try await runOutline()
        case .writeAll: try await runWriteAll()
        case .critique: try await runCritique(engine: engine())
        case .metadata: try await runMetadata(engine: engine())
        case .rewrite(let kind, let target): try await runRewrite(kind, target: target)
        case .push: try await upload(status: .draft, date: nil)
        case .updateLive:
            if draft.phase == .scheduled, let date = draft.scheduledAt, date > .now {
                try await upload(status: .future, date: date)
            } else {
                try await upload(status: .publish, date: nil)
            }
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
        try Task.checkCancellation()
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
        if let old = draft.markdown.nonEmpty { undoMarkdown = old }
        draft.phase = .writing
        draft.markdown = ""

        var text = ""
        var usage: Usage?
        let clock = ContinuousClock()
        var lastFlush = clock.now
        do {
            for try await event in stream {
                switch event {
                case .textDelta(let delta):
                    text += delta
                    let now = clock.now
                    if lastFlush.duration(to: now) > .milliseconds(100) {   // UI nicht bei jedem Token neu zeichnen
                        draft.markdown = text
                        lastFlush = now
                    }
                case .usage(let value):
                    usage = Self.merge(usage, value)
                case .stop:
                    break
                }
            }
        } catch {
            settleWriting(text: text, usage: usage)
            throw error
        }
        settleWriting(text: text, usage: usage)
        try Task.checkCancellation()

        if SettingsKey.styleCheckEnabled {
            step = .critiquing
            progressText = "Stil-Check läuft…"
            try await runCritique(engine: engine)
        }
        step = .metadata
        progressText = "Titel, Tags & SEO…"
        try await runMetadata(engine: engine)
    }

    private func settleWriting(text rawText: String, usage: Usage?) {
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
        if let usage { draft.costUSD += usage.estimatedCostUSD(model: .sonnet) }
        draft.phase = text.trimmed.isEmpty ? .outline : .editing
    }

    /// Stream-Usage kann in mehreren Teilen kommen – je Feld das Maximum nehmen.
    private static func merge(_ current: Usage?, _ next: Usage) -> Usage {
        guard var merged = current else { return next }
        merged.inputTokens = max(merged.inputTokens, next.inputTokens)
        merged.outputTokens = max(merged.outputTokens, next.outputTokens)
        merged.cacheReadInputTokens = max(merged.cacheReadInputTokens, next.cacheReadInputTokens)
        merged.cacheCreationInputTokens = max(merged.cacheCreationInputTokens, next.cacheCreationInputTokens)
        return merged
    }

    private func runCritique(engine: StyleEngine) async throws {
        guard draft.markdown.nonEmpty != nil else { throw AppError.emptyDraft }
        let untouched = !draft.hasUserEdits
        let result = try await engine.critiqueAndRevise(markdown: draft.markdown, briefing: draft.briefing,
                                                        attachments: draft.briefingAttachments, dossier: dossier)
        try Task.checkCancellation()
        draft.critique = result
        if let revised = result.revisedMarkdown.nonEmpty {
            undoMarkdown = draft.markdown
            draft.markdown = revised
            if untouched { draft.aiMarkdown = revised }
        }
    }

    private func runMetadata(engine: StyleEngine) async throws {
        guard draft.markdown.nonEmpty != nil else { throw AppError.emptyDraft }
        let metadata = try await engine.metadata(for: draft.markdown, attachments: draft.briefingAttachments,
                                                 categories: app.categories.map(\.name))
        try Task.checkCancellation()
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
        try Task.checkCancellation()
        guard let replacement = result.nonEmpty else { return }
        undoMarkdown = draft.markdown
        switch target {
        case .whole:
            draft.markdown = replacement.trimmed
        case .passage(let text):
            guard let range = draft.markdown.range(of: text) else { throw AppError.passageNotFound }
            draft.markdown.replaceSubrange(range, with: replacement.trimmed)
        }
    }

    private func runPublish(at date: Date?) async throws {
        if let date {
            try await upload(status: .future, date: date)
            draft.scheduledAt = date
            draft.phase = .scheduled
        } else {
            try await upload(status: .publish, date: nil)
            draft.scheduledAt = nil
            draft.phase = .published
        }
    }

    private func runLearn() async throws {
        let engine = try engine()
        guard draft.hasUserEdits else { throw AppError.nothingToLearn }
        let notes = try await engine.learnings(original: draft.aiMarkdown, edited: draft.markdown, dossier: dossier)
        try Task.checkCancellation()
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
    private func upload(status: PostStatus, date: Date?) async throws {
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
            attachment.store(uploaded)
            media[attachment.id] = uploaded
            try Task.checkCancellation()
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

        let payload = PostPayload(
            title: draft.displayTitle, content: content, excerpt: draft.excerpt.nonEmpty,
            status: status, date: date, slug: draft.slug.nonEmpty,
            categories: categoryIDs, tags: tagIDs,
            featuredMedia: images.first.flatMap { media[$0.id]?.id }, meta: meta)

        try Task.checkCancellation()
        let post: WPPost
        if let id = draft.wpPostID {
            do {
                post = try await wordpress.updatePost(id: id, payload)
            } catch KopfstimmeError.http(status: let code, message: _) where code == 404 || code == 410 {
                post = try await wordpress.createPost(payload)   // Post wurde in WordPress gelöscht
            }
        } else {
            post = try await wordpress.createPost(payload)
        }
        draft.wpPostID = post.id
        draft.wpLink = post.link?.absoluteString
        if status == .draft { draft.phase = .inWordPress }
    }
}
