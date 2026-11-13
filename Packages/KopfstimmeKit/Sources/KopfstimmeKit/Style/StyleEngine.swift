import Foundation

/// Die Stil-Engine: Dossier bauen, Beispiele finden, gliedern, schreiben, lektorieren, Metadaten, Umschreiben, Lernen.
///
/// Empfohlene Reihenfolge in der App:
/// `similarPosts` → `outline` → `writeDraft` (Stream) → `critiqueAndRevise` → `metadata`;
/// nach eigenen Korrekturen `learnings` und die Ergebnisse an `StyleDossier.learnings` anhängen.
public struct StyleEngine: Sendable {
    let client: ClaudeClient
    /// Wer schreibt, für welchen Blog – fließt in alle Prompts ein.
    public let author: AuthorProfile

    public init(client: ClaudeClient, author: AuthorProfile = .neutral) {
        self.client = client
        self.author = author
    }

    /// Wirft `.incomplete`, wenn die Antwort wegen max_tokens abgeschnitten wurde.
    static func requireComplete(_ response: MessagesResponse, what: String) throws {
        if response.isTruncated {
            throw KopfstimmeError.incomplete("\(what) wurde abgeschnitten, weil das Token-Budget aufgebraucht war. Versuch es nochmal oder kürze das Material.")
        }
    }

    // MARK: - 1. Dossier

    /// Fortschritt beim Dossier: erst denkt Claude (ohne sichtbaren Text), dann wächst der Text.
    public enum DossierProgress: Sendable, Equatable {
        /// Anfrage läuft, Claude analysiert die Posts.
        case analyzing(postCount: Int)
        /// So viele Zeichen des Dossiers sind schon da.
        case writing(characters: Int)
    }

    /// Erwartete Länge eines Dossiers in Zeichen – nur für die Fortschrittsanzeige.
    public static let expectedDossierCharacters = 9_000

    /// Opus: analysiert bis zu ~40 Posts → Stil-Dossier (Markdown, deutsch).
    /// Gestreamt, damit die Oberfläche Fortschritt zeigen kann und keine minutenlange Anfrage ohne
    /// Lebenszeichen hängt.
    public func buildDossier(from posts: [WPPost], blogName: String,
                             onProgress: (@Sendable (DossierProgress) -> Void)? = nil) async throws -> StyleDossier {
        let samples = posts.map(Self.sample)
        let chosen = PostSelection.dossierCorpus(samples, limit: 40)
        guard !chosen.isEmpty else {
            throw KopfstimmeError.claude(
                type: "no_posts",
                message: "Für das Stil-Dossier wurden keine ausreichend langen Beiträge gefunden."
            )
        }
        var profile = author
        if !blogName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { profile.blogName = blogName }
        let request = Self.dossierRequest(samples: chosen.map { samples[$0] }, author: profile)
        onProgress?(.analyzing(postCount: chosen.count))
        var text = ""
        var stopReason: String?
        for try await event in client.stream(request) {
            switch event {
            case .textDelta(let delta):
                text += delta
                onProgress?(.writing(characters: text.count))
            case .stop(let reason):
                stopReason = reason
            case .usage:
                break
            }
        }
        if stopReason == StopReason.maxTokens {
            throw KopfstimmeError.incomplete("Das Stil-Dossier wurde abgeschnitten, weil das Token-Budget aufgebraucht war. Versuch es nochmal.")
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw KopfstimmeError.incomplete("Claude hat kein Stil-Dossier geliefert. Versuch es nochmal.")
        }
        var markdown = TextTools.cleanModelMarkdown(text)
        // Falls das Modell doch eine H1 voranstellt (z. B. "# Stil-Dossier"), entfernen – promptText setzt sie selbst.
        if markdown.hasPrefix("# ") {
            markdown = TextTools.cleanModelMarkdown(markdown, dropLeadingH1: true)
        }
        return StyleDossier(
            markdown: markdown,
            learnings: [],
            examplePostIDs: PostSelection.examplePostIDs(chosen.map { samples[$0] }),
            version: 1,
            updatedAt: .now
        )
    }

    static func dossierRequest(samples: [PostSample], author: AuthorProfile) -> MessagesRequest {
        let metrics = StyleMetrics.compute(samples)
        let posts = samples.map { (sample: $0, headings: headings(in: $0.contentRaw), captions: captions(in: $0.contentRaw)) }
        return MessagesRequest(
            model: .opus,
            // Gestreamt: großzügiges Budget, Denken zählt mit.
            maxTokens: MessagesRequest.defaultStreamingMaxTokens,
            system: [.text(Prompts.dossierSystem)],
            messages: [.user(Prompts.dossierUser(author: author, metrics: metrics, posts: posts))],
            effort: .high
        )
    }

    // MARK: - 2. Ähnliche Beiträge

    /// lokal, ohne API: TF-IDF/Kosinus über plainText + Titel; bevorzugt gleiche Kategorie
    public func similarPosts(to briefing: Briefing, in corpus: [WPPost], count: Int = 3) -> [WPPost] {
        similarPosts(to: briefing, in: corpus, count: count, preferredCategoryID: nil)
    }

    /// Wie `similarPosts`, garantiert aber abseits des Main Actors (für große Korpora aus der UI heraus).
    @concurrent
    public func similarPostsInBackground(to briefing: Briefing, in corpus: [WPPost], count: Int = 3,
                                         preferredCategoryID: Int? = nil) async -> [WPPost] {
        similarPosts(to: briefing, in: corpus, count: count, preferredCategoryID: preferredCategoryID)
    }

    /// Variante mit bekannter Kategorie-ID (die App kennt die WPTerm-Zuordnung Name → ID).
    /// Ohne ID fließt der Kategoriename als zusätzlicher Suchbegriff ein.
    public func similarPosts(to briefing: Briefing, in corpus: [WPPost], count: Int,
                             preferredCategoryID: Int?) -> [WPPost] {
        guard count > 0, !corpus.isEmpty else { return [] }
        let documents = corpus.map { post in
            TextSimilarity.Document(
                title: post.title,
                text: post.plainText,
                preferredCategory: preferredCategoryID.map { post.categories.contains($0) } ?? false
            )
        }
        let category = briefing.category ?? ""
        let queryText = [briefing.notes, briefing.personalMoment, category, category].joined(separator: "\n")
        let ranked = TextSimilarity.rank(queryTitle: briefing.topic, queryText: queryText, documents: documents)

        // Keine verwertbaren Suchbegriffe → einfach die neuesten Beiträge.
        if ranked.allSatisfy({ $0.score == 0 }) {
            return ranked.map { corpus[$0.index] }
                .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
                .prefix(count)
                .map { $0 }
        }
        return ranked.prefix(count).map { corpus[$0.index] }
    }

    // MARK: - 3. Gliederung

    /// Sonnet, Structured Output, liest Links per web_fetch, sieht Bilder/PDFs
    public func outline(for briefing: Briefing, attachments: [BriefingAttachment],
                        dossier: StyleDossier, examples: [WPPost]) async throws -> Outline {
        // Schritt A (nur mit Links): Fakten per web_fetch sammeln. Server-Tools und Structured Outputs
        // werden bewusst nicht kombiniert.
        var materialNotes = ""
        if let request = Self.materialRequest(for: briefing) {
            let response = try await client.sendResolvingPauses(request)
            try Self.requireComplete(response, what: "Die Recherche zu deinen Links")
            materialNotes = response.text
        }
        // Schritt B: strukturierte Gliederung.
        let request = Self.outlineRequest(for: briefing, materialNotes: materialNotes, attachments: attachments,
                                          dossier: dossier, examples: examples.map(Self.example), author: author)
        let wire = try await client.sendJSON(request, as: OutlineWire.self)
        return wire.outline
    }

    /// nil, wenn das Briefing keine Links enthält.
    static func materialRequest(for briefing: Briefing) -> MessagesRequest? {
        guard !briefing.links.isEmpty else { return nil }
        return MessagesRequest(
            model: .sonnet,
            maxTokens: MessagesRequest.defaultMaxTokens,
            system: [.text(Prompts.materialSystem)],
            messages: [.user(Prompts.materialUser(briefing))],
            tools: [.webFetch(maxUses: min(briefing.links.count + 2, 10), maxContentTokens: 20_000)],
            effort: .low
        )
    }

    static func outlineRequest(for briefing: Briefing, materialNotes: String, attachments: [BriefingAttachment],
                               dossier: StyleDossier, examples: [ExampleText],
                               author: AuthorProfile = .neutral) -> MessagesRequest {
        var content: [ContentBlock] = [.text(Prompts.outlineUser(briefing, materialNotes: materialNotes,
                                                                 attachments: attachments, author: author))]
        content += Prompts.attachmentBlocks(attachments)
        return MessagesRequest(
            model: .sonnet,
            maxTokens: MessagesRequest.defaultMaxTokens,
            system: Prompts.systemBlocks(dossier: dossier, examples: examples, task: Prompts.outlineTask(author),
                                         author: author),
            messages: [ChatMessage(role: .user, content: content)],
            jsonSchema: StyleSchemas.outline,
            effort: .high
        )
    }

    // MARK: - 4. Entwurf

    /// Sonnet, Streaming, Markdown; System-Prompt (Dossier + Beispiele) mit Cache 1h
    public func writeDraft(for briefing: Briefing, outline: Outline, attachments: [BriefingAttachment],
                           dossier: StyleDossier, examples: [WPPost]) -> AsyncThrowingStream<StreamEvent, Error> {
        client.stream(Self.draftRequest(for: briefing, outline: outline, attachments: attachments,
                                        dossier: dossier, examples: examples.map(Self.example), author: author))
    }

    static func draftRequest(for briefing: Briefing, outline: Outline, attachments: [BriefingAttachment],
                             dossier: StyleDossier, examples: [ExampleText],
                             author: AuthorProfile = .neutral) -> MessagesRequest {
        var content: [ContentBlock] = [.text(Prompts.draftUser(briefing, outline: outline, attachments: attachments,
                                                               author: author))]
        // PDFs wurden in der Gliederung ausgewertet; für den Entwurf reichen die Bilder (spart Tokens).
        content += Prompts.attachmentBlocks(attachments, includePDFs: false)
        return MessagesRequest(
            model: .sonnet,
            maxTokens: MessagesRequest.defaultStreamingMaxTokens,
            system: Prompts.systemBlocks(dossier: dossier, examples: examples, task: Prompts.draftTask(author),
                                         author: author),
            messages: [ChatMessage(role: .user, content: content)],
            effort: .high
        )
    }

    // MARK: - 5. Kritik & Überarbeitung

    /// Opus: bewertet gegen Dossier & Material, liefert überarbeitete Fassung
    public func critiqueAndRevise(markdown: String, briefing: Briefing, attachments: [BriefingAttachment],
                                  dossier: StyleDossier) async throws -> Critique {
        let request = Self.critiqueRequest(markdown: markdown, briefing: briefing, attachments: attachments,
                                           dossier: dossier, author: author)
        let wire = try await client.sendJSON(request, as: CritiqueWire.self)
        return wire.critique(fallbackMarkdown: markdown)
    }

    static func critiqueRequest(markdown: String, briefing: Briefing, attachments: [BriefingAttachment],
                                dossier: StyleDossier, author: AuthorProfile = .neutral) -> MessagesRequest {
        var content: [ContentBlock] = [.text(Prompts.critiqueUser(markdown: markdown, briefing: briefing,
                                                                  attachments: attachments, author: author))]
        content += Prompts.attachmentBlocks(attachments)
        // Überarbeitete Fassung + Befunde + Denken: großzügig, lange Entwürfe bekommen mehr.
        let words = TextTools.wordCount(markdown)
        return MessagesRequest(
            model: .opus,
            maxTokens: min(max(24_000, words * 6 + 16_000), 48_000),
            system: Prompts.systemBlocks(dossier: dossier, examples: [], task: Prompts.critiqueTask(author),
                                         author: author),
            messages: [ChatMessage(role: .user, content: content)],
            jsonSchema: StyleSchemas.critique,
            effort: .high
        )
    }

    // MARK: - 6. Metadaten

    /// Haiku, Structured Output
    public func metadata(for markdown: String, attachments: [BriefingAttachment],
                         categories: [String]) async throws -> PostMetadata {
        let request = Self.metadataRequest(for: markdown, attachments: attachments, categories: categories,
                                           author: author)
        let wire = try await client.sendJSON(request, as: MetadataWire.self)
        return wire.metadata(attachments: attachments, categories: categories)
    }

    static func metadataRequest(for markdown: String, attachments: [BriefingAttachment],
                                categories: [String], author: AuthorProfile = .neutral) -> MessagesRequest {
        var content: [ContentBlock] = [.text(Prompts.metadataUser(markdown: markdown, attachments: attachments,
                                                                  categories: categories))]
        content += Prompts.attachmentBlocks(attachments, includePDFs: false)
        return MessagesRequest(
            model: .haiku,
            maxTokens: 8_000,
            system: [.text(Prompts.about(author)), .text(Prompts.metadataTask(author))],
            messages: [ChatMessage(role: .user, content: content)],
            jsonSchema: StyleSchemas.metadata(categories: categories),
            effort: .low
        )
    }

    // MARK: - 7. Umschreiben

    /// Sonnet: einen Abschnitt umschreiben ("emotionaler", "kürzer", …)
    public func rewrite(passage: String, instruction: String, context: String,
                        dossier: StyleDossier) async throws -> String {
        let request = Self.rewriteRequest(passage: passage, instruction: instruction, context: context,
                                          dossier: dossier, author: author)
        let response = try await client.send(request)
        // Abgeschnittene Fassung darf nie den Text ersetzen.
        try Self.requireComplete(response, what: "Die umgeschriebene Fassung")
        return Self.cleanRewrite(response.text)
    }

    static func rewriteRequest(passage: String, instruction: String, context: String,
                               dossier: StyleDossier, author: AuthorProfile = .neutral) -> MessagesRequest {
        let words = TextTools.wordCount(passage)
        return MessagesRequest(
            model: .sonnet,
            // Denken + Ausgabe (bis ~1,5× Original); lange Passagen bekommen mehr.
            maxTokens: min(max(MessagesRequest.defaultMaxTokens, words * 6 + 12_000), 48_000),
            system: Prompts.systemBlocks(dossier: dossier, examples: [], task: Prompts.rewriteTask(author),
                                         author: author),
            messages: [.user(Prompts.rewriteUser(passage: passage, instruction: instruction, context: context))],
            effort: .high
        )
    }

    /// Entfernt Zäune und versehentlich mitgelieferte <passage>-Tags.
    static func cleanRewrite(_ text: String) -> String {
        var s = TextTools.cleanModelMarkdown(text)
        if s.hasPrefix("<passage>") { s.removeFirst("<passage>".count) }
        if s.hasSuffix("</passage>") { s.removeLast("</passage>".count) }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 8. Lernnotizen

    /// Opus: vergleicht KI-Fassung mit der korrigierten Fassung → neue Lernnotizen (max. 5)
    public func learnings(original: String, edited: String, dossier: StyleDossier) async throws -> [String] {
        let a = original.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = edited.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty, !b.isEmpty, a != b else { return [] }
        let request = Self.learningsRequest(original: a, edited: b, dossier: dossier, author: author)
        let wire = try await client.sendJSON(request, as: LearningsWire.self)
        return wire.filtered(existing: dossier.learnings)
    }

    static func learningsRequest(original: String, edited: String, dossier: StyleDossier,
                                 author: AuthorProfile = .neutral) -> MessagesRequest {
        MessagesRequest(
            model: .opus,
            maxTokens: MessagesRequest.defaultMaxTokens,
            system: Prompts.systemBlocks(dossier: dossier, examples: [], task: Prompts.learningsTask(author),
                                         author: author),
            messages: [.user(Prompts.learningsUser(original: original, edited: edited))],
            jsonSchema: StyleSchemas.learnings,
            effort: .medium
        )
    }

    // MARK: - Helfer

    static func sample(_ post: WPPost) -> PostSample {
        PostSample(id: post.id, title: post.title, plainText: post.plainText, contentRaw: post.contentRaw,
                   date: post.date, categories: post.categories)
    }

    /// Beispieltext für die Prompts – gleiche Kürzung in Gliederung und Entwurf, damit der Cache greift.
    static func example(_ post: WPPost) -> ExampleText {
        ExampleText(title: post.title, text: TextTools.truncateWords(post.plainText, maxWords: 1_800))
    }

    /// Zwischenüberschriften (h2–h4) als Klartext aus Block-HTML.
    static func headings(in html: String) -> [String] {
        matches(of: "<h[2-4][^>]*>(.*?)</h[2-4]>", in: html)
    }

    /// Bildunterschriften (figcaption) als Klartext aus Block-HTML.
    static func captions(in html: String) -> [String] {
        matches(of: "<figcaption[^>]*>(.*?)</figcaption>", in: html)
    }

    private static func matches(of pattern: String, in html: String) -> [String] {
        guard !html.isEmpty,
              let regex = RegexText.regex(pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
        else { return [] }
        let range = NSRange(html.startIndex..., in: html)
        return regex.matches(in: html, range: range).compactMap { match -> String? in
            guard match.numberOfRanges > 1, let r = Range(match.range(at: 1), in: html) else { return nil }
            let text = Gutenberg.plainText(fromHTML: String(html[r]))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
    }
}
