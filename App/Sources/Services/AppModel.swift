import Foundation
import Observation
import SwiftData
import KopfstimmeKit

/// Zentrale App-Zustände: Zugänge (aus dem Schlüsselbund), Korpus, Kategorien und laufende Pipelines.
@Observable @MainActor
final class AppModel {
    enum Connection: Equatable {
        case none
        case checking
        case connected(String)
        case failed(String)

        var isConnected: Bool {
            if case .connected = self { return true }
            return false
        }
    }

    private let keychain = KeychainStore()
    private let corpusStore = CorpusStore()
    @ObservationIgnored private var pipelines: [UUID: DraftPipeline] = [:]

    private(set) var claude: ClaudeClient?
    private(set) var wordpress: WordPressClient?
    private(set) var wordpressCredentials: WordPressCredentials?
    private(set) var claudeState: Connection = .none
    private(set) var wordpressState: Connection = .none
    /// Die letzten vier Zeichen des Keys – zum Wiedererkennen, nicht geheim.
    private(set) var claudeKeyHint: String?

    private(set) var corpus: [WPPost] = []
    private(set) var categories: [WPTerm] = []
    private(set) var corpusUpdatedAt: Date?

    private(set) var isOnboarded: Bool
    /// Statuszeile während das Stil-Dossier entsteht (`nil` = nichts los).
    private(set) var styleLearningStatus: String?
    /// Die gerade arbeitende Pipeline (für die Statuskapsel auf dem iPhone).
    var activePipeline: DraftPipeline?
    /// Wird von „Neuer Post“ (⌘N, Kapsel) gesetzt und von der Entwurfsliste eingelöst.
    var pendingNewDraft = false

    var styleEngine: StyleEngine? {
        guard let claude else { return nil }
        return StyleEngine(client: claude)
    }

    var blogName: String {
        wordpressCredentials?.siteURL.host() ?? "kopfnotiz.de"
    }

    init() {
        isOnboarded = UserDefaults.standard.bool(forKey: SettingsKey.onboarded)
        if let key = keychain.string(for: .claudeAPIKey)?.trimmed, !key.isEmpty {
            claude = ClaudeClient(apiKey: key)
            claudeKeyHint = String(key.suffix(4))
            claudeState = .connected("Gespeichert")
        }
        if let data = keychain.data(for: .wordpressCredentials),
           let credentials = try? JSONDecoder().decode(WordPressCredentials.self, from: data) {
            wordpressCredentials = credentials
            wordpress = WordPressClient(credentials: credentials)
            wordpressState = .connected(credentials.username)
        }
    }

    /// Lädt den lokalen Korpus-Cache und frische Kategorien.
    func bootstrap() async {
        if let snapshot = await corpusStore.load() {
            corpus = snapshot.posts
            categories = snapshot.categories
            corpusUpdatedAt = snapshot.updatedAt
        }
        if wordpress != nil {
            try? await loadCategories()
        }
    }

    func finishOnboarding() {
        isOnboarded = true
        UserDefaults.standard.set(true, forKey: SettingsKey.onboarded)
    }

    func requestNewDraft() {
        pendingNewDraft = true
    }

    // MARK: Claude

    /// Prüft den Key mit einem Mini-Ping und legt ihn erst dann in den Schlüsselbund.
    func saveClaudeKey(_ rawKey: String) async throws {
        let key = rawKey.trimmed
        let client = ClaudeClient(apiKey: key)
        claudeState = .checking
        do {
            try await client.validateKey()
            try keychain.set(key, for: .claudeAPIKey)
        } catch {
            claudeState = .failed(userMessage(for: error))
            throw error
        }
        claude = client
        claudeKeyHint = String(key.suffix(4))
        claudeState = .connected("Key funktioniert")
    }

    func removeClaudeKey() {
        keychain.delete(.claudeAPIKey)
        claude = nil
        claudeKeyHint = nil
        claudeState = .none
    }

    // MARK: WordPress

    func connectWordPress(_ credentials: WordPressCredentials) async throws {
        let client = WordPressClient(credentials: credentials)
        wordpressState = .checking
        let name: String
        do {
            name = try await client.currentUserName()
            try keychain.set(JSONEncoder().encode(credentials), for: .wordpressCredentials)
        } catch {
            wordpressState = .failed(userMessage(for: error))
            throw error
        }
        wordpressCredentials = credentials
        wordpress = client
        wordpressState = .connected(name)
        try? await loadCategories()
    }

    func disconnectWordPress() {
        keychain.delete(.wordpressCredentials)
        wordpress = nil
        wordpressCredentials = nil
        wordpressState = .none
        categories = []
    }

    func loadCategories() async throws {
        guard let wordpress else { throw AppError.wordpressMissing }
        categories = try await wordpress.categories().sorted { $0.name < $1.name }
        await persistSnapshot()
    }

    /// Holt die letzten Posts (Standard 60) als Stil-Korpus.
    @discardableResult
    func refreshCorpus(limit: Int = 60) async throws -> [WPPost] {
        guard let wordpress else { throw AppError.wordpressMissing }
        let posts = try await wordpress.fetchRecentPosts(limit: limit)
        corpus = posts
        corpusUpdatedAt = .now
        if let fresh = try? await wordpress.categories() {
            categories = fresh.sorted { $0.name < $1.name }
        }
        await persistSnapshot()
        return posts
    }

    private func persistSnapshot() async {
        let snapshot = CorpusStore.Snapshot(posts: corpus, categories: categories, updatedAt: corpusUpdatedAt ?? .now)
        try? await corpusStore.save(snapshot)
    }

    // MARK: Stil

    /// Lädt bei Bedarf den Korpus und lässt Opus ein neues Stil-Dossier schreiben.
    /// Bestehende Lernnotizen und Lieblingsbeispiele bleiben erhalten.
    func learnStyle(into profile: StyleProfile) async throws {
        guard let engine = styleEngine else { throw AppError.claudeMissing }
        defer { styleLearningStatus = nil }
        if corpus.isEmpty || wordpress != nil {
            styleLearningStatus = "Ich lese deine Posts…"
            try await refreshCorpus()
        }
        styleLearningStatus = "Ich analysiere deinen Stil – das dauert ein, zwei Minuten…"
        let fresh = try await engine.buildDossier(from: Array(corpus.prefix(40)), blogName: blogName)
        let previous = profile.dossier
        var merged = fresh
        if let previous {
            merged.learnings = previous.learnings
            merged.examplePostIDs = previous.examplePostIDs
            merged.version = previous.version + 1
        }
        merged.updatedAt = .now
        profile.dossier = merged
        profile.corpusUpdatedAt = corpusUpdatedAt
        profile.postCount = corpus.count
    }

    // MARK: Pipelines

    /// Eine Pipeline je Entwurf – sie läuft weiter, auch wenn du die Ansicht verlässt.
    func pipeline(for draft: Draft) -> DraftPipeline {
        if let existing = pipelines[draft.id] { return existing }
        let pipeline = DraftPipeline(draft: draft, app: self)
        pipelines[draft.id] = pipeline
        return pipeline
    }

    /// Vor dem Löschen eines Entwurfs aufrufen: bricht den laufenden Schritt ab und wartet, bis er wirklich
    /// beendet ist – erst danach darf SwiftData das Objekt löschen.
    func discardPipeline(for draftID: UUID) async {
        guard let pipeline = pipelines.removeValue(forKey: draftID) else { return }
        await pipeline.cancelAndWait()
        if activePipeline === pipeline { activePipeline = nil }
    }

    /// Wartet auf einen laufenden Schritt des Entwurfs (z. B. bevor Material gelöscht wird).
    func cancelPipelineAndWait(for draftID: UUID) async {
        await pipelines[draftID]?.cancelAndWait()
    }
}
