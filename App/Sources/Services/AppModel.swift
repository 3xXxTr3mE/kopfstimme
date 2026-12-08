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

    /// Gemeinsamer Client für Kleinkram (Key-Prüfung, Sprach-Aufräumen). Pipelines holen sich mit
    /// `makeClaudeClient()` je Schritt einen eigenen – so stimmt die Kostenzuordnung pro Entwurf.
    private(set) var claude: ClaudeClient?
    @ObservationIgnored private var claudeKey: String?
    private(set) var wordpress: WordPressClient?
    private(set) var wordpressCredentials: WordPressCredentials?
    private(set) var claudeState: Connection = .none
    private(set) var wordpressState: Connection = .none
    /// Die letzten vier Zeichen des Keys – zum Wiedererkennen, nicht geheim.
    private(set) var claudeKeyHint: String?

    private(set) var corpus: [WPPost] = []
    private(set) var categories: [WPTerm] = []
    /// Was der Blog per REST annimmt (SEO-Felder, Newsletter, Mastodon). Gecacht, beim Start aufgefrischt.
    private(set) var siteFeatures: WPSiteFeatures? = DemoData.siteFeatures ?? SettingsKey.storedSiteFeatures
    private(set) var corpusUpdatedAt: Date?

    private(set) var isOnboarded: Bool
    /// Statuszeile während das Stil-Dossier entsteht (`nil` = nichts los).
    private(set) var styleLearningStatus: String?
    /// Fortschritt beim Stil-Lernen (0…1), `nil` = nichts los. Geschätzt: Posts laden → Claude denkt → Text wächst.
    private(set) var styleLearningProgress: Double?
    /// Claude liefert schon Text – ab dann zählt der Text statt der Uhr.
    @ObservationIgnored private var styleDossierIsWriting = false
    /// Läuft gerade „Stil lernen“? Ein zweiter Start wird dann ignoriert (Views: Button sperren).
    private(set) var isLearningStyle = false
    /// Zählt Lern-Läufe hoch: Fortschritts-Events eines beendeten Laufs werden daran erkannt und verworfen.
    @ObservationIgnored private var styleLearningGeneration = 0
    /// Die gerade arbeitende Pipeline (für die Statuskapsel auf dem iPhone).
    var activePipeline: DraftPipeline?
    /// Wird von „Neuer Post“ (⌘N, Kapsel) gesetzt und von der Entwurfsliste eingelöst.
    var pendingNewDraft = false

    /// Autor- und Blog-Angaben aus WordPress (Name aus `users/me`, Blog aus `/wp-json`) für die Prompts.
    private(set) var authorProfile: AuthorProfile = SettingsKey.storedAuthorProfile ?? .neutral
    /// Letzter Hintergrundfehler (Korpus-Cache, Kategorien, Blog-Infos) – für einen dezenten Hinweis in der UI.
    /// `nil` = alles gut. Wird beim nächsten Erfolg zurückgesetzt.
    private(set) var backgroundIssue: String?
    /// Speicher-Modus von SwiftData (iCloud / nur lokal / nur im Speicher) – für ein Warn-Banner.
    var storageMode: ModelContainerFactory.StorageMode { ModelContainerFactory.storageMode }

    /// Eigener Client je Vorgang: dessen Kosten-Hauptbuch gehört dann nur diesem Vorgang.
    func makeClaudeClient() -> ClaudeClient? {
        guard let claudeKey else { return nil }
        return ClaudeClient(apiKey: claudeKey)
    }

    /// Stil-Engine mit frischem Client und dem aktuellen Autor-Profil.
    var styleEngine: StyleEngine? {
        guard let client = makeClaudeClient() else { return nil }
        return StyleEngine(client: client, author: authorProfile)
    }

    /// Anzeigename des Blogs: Name aus WordPress, sonst Host, sonst neutral.
    var blogName: String {
        if let name = authorProfile.blogName.nonEmpty { return name }
        return wordpressCredentials?.siteURL.host() ?? "dein Blog"
    }

    /// Wie `blogName`, aber für „auf …“/„in …“ (Dativ): echter Name bzw. Adresse unverändert,
    /// ohne Verbindung „deinem Blog“ statt „dein Blog“.
    var blogNameDative: String {
        if let name = authorProfile.blogName.nonEmpty { return name }
        return wordpressCredentials?.siteURL.host() ?? "deinem Blog"
    }

    init() {
        isOnboarded = UserDefaults.standard.bool(forKey: SettingsKey.onboarded) || DemoData.isActive
        #if DEBUG
        if DemoData.fakesConnection {
            applyDemoConnection()
            return
        }
        #endif
        if let key = keychain.string(for: .claudeAPIKey)?.trimmed, !key.isEmpty {
            claude = ClaudeClient(apiKey: key)
            claudeKey = key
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

    #if DEBUG
    /// `-demoConnected YES`: Claude-Key und Beispielblog vortäuschen – ohne Schlüsselbund, Post-Cache und Netz.
    /// Der WordPress-Client zeigt auf eine `.invalid`-Adresse, versehentliche Aufrufe scheitern also lokal.
    private func applyDemoConnection() {
        let demoKey = "sk-ant-demo-0000"
        claude = ClaudeClient(apiKey: demoKey)
        claudeKey = demoKey
        claudeKeyHint = String(demoKey.suffix(4))
        claudeState = .connected("Key funktioniert")
        wordpressCredentials = WordPressCredentials(siteURL: DemoData.connectedSiteURL, username: "patrick", appPassword: "")
        wordpress = WordPressClient(credentials: DemoData.unreachableCredentials)
        wordpressState = .connected("patrick")
        authorProfile = DemoData.connectedAuthor
        corpus = DemoData.connectedCorpus
        categories = DemoData.connectedCategories
        corpusUpdatedAt = .now.addingTimeInterval(-2 * 3_600)
    }
    #endif

    /// Lädt den lokalen Korpus-Cache und frische Kategorien.
    func bootstrap() async {
        #if DEBUG
        if DemoData.fakesConnection { return }
        #endif
        if let snapshot = await corpusStore.load() {
            corpus = snapshot.posts
            categories = snapshot.categories
            corpusUpdatedAt = snapshot.updatedAt
        }
        if wordpress != nil {
            do {
                try await loadCategories()
            } catch {
                if !isCancellation(error) { report("Kategorien konnten nicht geladen werden: \(userMessage(for: error))") }
            }
            await refreshAuthorProfile()
            await refreshSiteFeatures()
        }
    }

    /// Fragt ab, was der Blog per REST annimmt. Scheitert das, bleibt der letzte Stand (best effort).
    @discardableResult
    func refreshSiteFeatures() async -> WPSiteFeatures? {
        guard let wordpress else { return siteFeatures }
        if let fresh = try? await wordpress.siteFeatures() {
            siteFeatures = fresh
            SettingsKey.storedSiteFeatures = fresh
        }
        return siteFeatures
    }

    private func report(_ issue: String) {
        backgroundIssue = issue
    }

    func dismissBackgroundIssue() {
        backgroundIssue = nil
    }

    /// Holt Autor-Name und Blog-Infos neu (best effort; alte Werte bleiben bei Fehlern erhalten).
    func refreshAuthorProfile() async {
        guard let wordpress else { return }
        var profile = authorProfile
        if let name = try? await wordpress.currentUserName() { profile.authorName = name }
        if let site = try? await wordpress.siteInfo() {
            profile.blogName = site.name
            profile.blogDescription = site.description
        }
        setAuthorProfile(profile)
    }

    private func setAuthorProfile(_ profile: AuthorProfile) {
        guard profile != authorProfile else { return }
        authorProfile = profile
        SettingsKey.storedAuthorProfile = profile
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
        let previousState = claudeState
        let hadWorkingKey = claude != nil
        claudeState = .checking
        do {
            try await client.validateKey()
            try keychain.set(key, for: .claudeAPIKey)
        } catch {
            if isCancellation(error) {
                claudeState = previousState
                throw error
            }
            // Vorübergehend (Netz, Überlastung): nicht „ungültig“ nennen. Ein gespeicherter Key bleibt unangetastet.
            let failure: Error = Self.isTransientCheckFailure(error)
                ? AppError.keyCheckUnavailable(userMessage(for: error))
                : error
            // Lief schon ein gültiger Key, bleibt sein Zustand sichtbar – der Fehler geht nur an den Aufrufer.
            claudeState = hadWorkingKey ? previousState : .failed(userMessage(for: failure))
            throw failure
        }
        claude = client
        claudeKey = key
        claudeKeyHint = String(key.suffix(4))
        claudeState = .connected("Key funktioniert")
    }

    /// Fehler, bei denen der Key trotzdem stimmen kann (Netz weg, 429, 5xx, Überlastung).
    nonisolated static func isTransientCheckFailure(_ error: any Error) -> Bool {
        if let urlError = error as? URLError {
            return [.timedOut, .networkConnectionLost, .cannotConnectToHost, .notConnectedToInternet,
                    .dnsLookupFailed, .cannotFindHost, .secureConnectionFailed, .internationalRoamingOff,
                    .dataNotAllowed, .callIsActive].contains(urlError.code)
        }
        guard let kit = error as? KopfstimmeError else { return false }
        switch kit {
        case .http(let status, _): return ClaudeClient.isRetryable(status: status, error: nil)
        case .claude: return ClaudeClient.isRetryable(status: 0, error: kit)
        case .incomplete: return true
        default: return false
        }
    }

    func removeClaudeKey() {
        keychain.delete(.claudeAPIKey)
        claude = nil
        claudeKey = nil
        claudeKeyHint = nil
        claudeState = .none
    }

    // MARK: WordPress

    /// Verbindet WordPress. Nur https; bei einem anderen Blog als bisher wird das Stil-Dossier zum Neu-Lernen
    /// markiert (`StyleProfile.needsRelearn`), sobald `markStyleForRelearnIfNeeded(in:)` läuft.
    func connectWordPress(_ credentials: WordPressCredentials) async throws {
        wordpressState = .checking
        do {
            try WordPressAuth.requireHTTPS(credentials.siteURL)
        } catch {
            wordpressState = .failed(userMessage(for: error))
            throw error
        }
        let client = WordPressClient(credentials: credentials)
        let name: String
        do {
            name = try await client.currentUserName()
            try keychain.set(JSONEncoder().encode(credentials), for: .wordpressCredentials)
        } catch {
            wordpressState = .failed(userMessage(for: error))
            throw error
        }
        CommentInbox.shared.reset()
        let previousHost = UserDefaults.standard.string(forKey: Self.lastBlogHostKey)
        let newHost = Self.bareHost(credentials.siteURL)
        if let previousHost, previousHost != newHost {
            siteFeatures = nil
            SettingsKey.storedSiteFeatures = nil
            // Anderer Blog: Korpus des alten Blogs verwerfen, Dossier passt nicht mehr.
            await clearCorpus()
            styleNeedsRelearn = true
            setAuthorProfile(.neutral)
        }
        UserDefaults.standard.set(newHost, forKey: Self.lastBlogHostKey)
        wordpressCredentials = credentials
        wordpress = client
        wordpressState = .connected(name)
        var profile = authorProfile
        profile.authorName = name
        setAuthorProfile(profile)
        do {
            try await loadCategories()
        } catch {
            if !isCancellation(error) { report("Kategorien konnten nicht geladen werden: \(userMessage(for: error))") }
        }
        await refreshAuthorProfile()
        await refreshSiteFeatures()
    }

    /// Für den Browser-Weg: prüft, dass der Rückruf vom angefragten Blog stammt (Host, `www.` egal) und https ist.
    /// - Returns: false, wenn die Freigabe im Browser abgelehnt wurde.
    @discardableResult
    func connectWordPress(callback: URL, requestedSite: URL) async throws -> Bool {
        guard let credentials = try WordPressAuth.credentials(fromCallback: callback, requestedSite: requestedSite) else {
            return false
        }
        try await connectWordPress(credentials)
        return true
    }

    /// Trennt WordPress: widerruft das Anwendungspasswort (best effort), löscht Zugang, Korpus-Cache und Blog-Infos.
    func disconnectWordPress() {
        let client = wordpress
        keychain.delete(.wordpressCredentials)
        wordpress = nil
        wordpressCredentials = nil
        wordpressState = .none
        categories = []
        siteFeatures = nil
        SettingsKey.storedSiteFeatures = nil
        corpus = []
        corpusUpdatedAt = nil
        setAuthorProfile(.neutral)
        CommentInbox.shared.reset()
        // Sofort von der Platte – ein späteres Löschen könnte sonst den Cache eines neu verbundenen Blogs treffen.
        CorpusStore.clearSynchronously()
        // Nur der Widerruf darf nachlaufen (Netz).
        if let client {
            Task { try? await client.revokeCurrentApplicationPassword() }
        }
    }

    private func clearCorpus() async {
        corpus = []
        corpusUpdatedAt = nil
        await corpusStore.clear()
    }

    /// Host des verbundenen Blogs (wie `bareHost`), `nil` ohne Verbindung.
    var currentSiteHost: String? {
        wordpressCredentials.map { Self.bareHost($0.siteURL) }
    }

    /// Wurde der Blog gewechselt, seit das Dossier gelernt wurde? Dann muss es neu gelernt werden.
    /// Wird beim Verbinden gesetzt; `markStyleForRelearnIfNeeded(in:)` überträgt es aufs `StyleProfile`.
    private(set) var styleNeedsRelearn = false

    /// Überträgt den Blog-Wechsel aufs (synchronisierte) Stil-Profil. Aus der Stil-Ansicht oder nach dem
    /// Verbinden mit einem ModelContext aufrufen.
    func markStyleForRelearnIfNeeded(in context: ModelContext) {
        let profile = StyleProfile.current(in: context)
        if let host = wordpressCredentials.map({ Self.bareHost($0.siteURL) }),
           !profile.blogHost.isEmpty, profile.blogHost != host, profile.dossier != nil {
            profile.needsRelearn = true
        }
        if styleNeedsRelearn, profile.dossier != nil { profile.needsRelearn = true }
        styleNeedsRelearn = false
    }

    private static let lastBlogHostKey = "lastWordPressHost"

    static func bareHost(_ url: URL) -> String {
        var host = (url.host() ?? "").lowercased()
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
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
        do {
            try await corpusStore.save(snapshot)
            if backgroundIssue?.hasPrefix("Der Post-Cache") == true { backgroundIssue = nil }
        } catch {
            report("Der Post-Cache konnte nicht gespeichert werden: \(error.localizedDescription)")
        }
    }

    // MARK: Stil

    /// Lädt bei Bedarf den Korpus und lässt Opus ein neues Stil-Dossier schreiben.
    /// Bestehende Lernnotizen und Lieblingsbeispiele bleiben erhalten.
    func learnStyle(into profile: StyleProfile) async throws {
        guard !isLearningStyle else { return }
        guard let engine = styleEngine else { throw AppError.claudeMissing }
        isLearningStyle = true
        styleLearningGeneration += 1
        let generation = styleLearningGeneration
        KeepAwake.begin()
        let started = Date.now
        styleDossierIsWriting = false
        // Während Claude denkt, kommt kein Text – die Anzeige kriecht dann zeitbasiert voran (nie über 45 %).
        let ticker = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, self.isStyleRunCurrent(generation), !self.styleDossierIsWriting,
                      let progress = self.styleLearningProgress, progress >= 0.15 else { continue }
                let seconds = Date.now.timeIntervalSince(started)
                self.raiseStyleProgress(0.15 + 0.30 * (1 - exp(-seconds / 70)))
            }
        }
        defer {
            ticker.cancel()
            styleLearningStatus = nil
            styleLearningProgress = nil
            styleDossierIsWriting = false
            isLearningStyle = false
            KeepAwake.end()
        }
        styleLearningProgress = 0.02
        if corpus.isEmpty || wordpress != nil {
            styleLearningStatus = "Ich lese deine Posts…"
            try await refreshCorpus()
        }
        raiseStyleProgress(0.15)
        styleLearningStatus = "Claude analysiert deine Posts…"
        let expected = Double(StyleEngine.expectedDossierCharacters)
        let fresh = try await engine.buildDossier(from: Array(corpus.prefix(40)), blogName: authorProfile.blogName) { [weak self] event in
            Task { @MainActor [weak self] in
                // Nachzügler eines beendeten Laufs dürfen die Anzeige nicht wiederbeleben.
                guard let self, self.isStyleRunCurrent(generation) else { return }
                switch event {
                case .analyzing(let count):
                    self.styleLearningStatus = "Claude analysiert \(count) Posts…"
                case .writing(let characters):
                    self.styleDossierIsWriting = true
                    self.styleLearningStatus = "Claude schreibt dein Stil-Dossier…"
                    self.raiseStyleProgress(0.45 + 0.53 * min(Double(characters) / expected, 1))
                }
            }
        }
        raiseStyleProgress(1)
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
        profile.needsRelearn = false
        profile.blogHost = wordpressCredentials.map { Self.bareHost($0.siteURL) } ?? ""
        styleNeedsRelearn = false
    }

    private func isStyleRunCurrent(_ generation: Int) -> Bool {
        isLearningStyle && styleLearningGeneration == generation
    }

    /// Fortschritt läuft nie rückwärts.
    private func raiseStyleProgress(_ value: Double) {
        styleLearningProgress = max(styleLearningProgress ?? 0, min(value, 1))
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

    /// Läuft für den Entwurf gerade ein Pipeline-Schritt?
    func isPipelineRunning(for draftID: UUID) -> Bool {
        pipelines[draftID]?.isRunning ?? false
    }

    /// Wartet auf einen laufenden Schritt des Entwurfs (z. B. bevor Material gelöscht wird).
    func cancelPipelineAndWait(for draftID: UUID) async {
        await pipelines[draftID]?.cancelAndWait()
    }
}
