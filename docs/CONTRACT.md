# API-Vertrag zwischen KopfstimmeKit und App

Dieser Vertrag ist verbindlich: Die Kit-Module implementieren **exakt** diese öffentlichen Signaturen,
die App benutzt nur diese. Zusätzliche öffentliche Helfer sind erlaubt, Änderungen an den Signaturen nicht.

Ziel: Swift 6 (strict concurrency), iOS 26 / macOS 26, nur Foundation (+ CryptoKit erlaubt). Keine Fremd-Abhängigkeiten.
Alle öffentlichen Typen sind `Sendable`. Netzwerk via `URLSession` (injizierbar für Tests).

## Besitz der Dateien (wer schreibt was)

| Ordner | Besitzer |
| --- | --- |
| `Packages/KopfstimmeKit/Sources/KopfstimmeKit/Support/` | Kit-Core-Agent (Fehler, JSON-Helfer, Logging) |
| `…/Claude/` | Kit-Core-Agent |
| `…/WordPress/` | Kit-Core-Agent |
| `…/Gutenberg/` | Kit-Core-Agent |
| `…/Style/` | Stil-Agent |
| `Packages/KopfstimmeKit/Tests/KopfstimmeKitTests/` | beide; Dateinamen-Präfix `Core…Tests.swift` bzw. `Style…Tests.swift` |
| `App/`, `ShareExtension/` | App-Agent |
| `Design/`, `App/Resources/Assets.xcassets`, `App/Resources/AppIcon.icon` | Icon-Agent |

## Support (Kit-Core)

```swift
public enum KopfstimmeError: Error, LocalizedError, Sendable, Equatable {
    case missingCredentials
    case invalidURL(String)
    case http(status: Int, message: String)
    case decoding(String)
    case claude(type: String, message: String)
    case wordpress(code: String, message: String)
    case cancelled
    case refusal(category: String?, explanation: String?)   // stop_reason "refusal"
    case incomplete(String)                                 // max_tokens erreicht / Stream ohne message_stop
    case insecureSite(String)                               // Blog nur per http
    case siteMismatch(expected: String, actual: String)     // WP-Freigabe von anderem Host
    case noThoughts                                          // „Kopf ausleeren“ ohne Gedanken, kein Request
    public var errorDescription: String? { get }   // deutsch, menschenlesbar
}
```

### Prüfung vor dem Senden (Support)

```swift
public struct PublishIssue: Sendable, Hashable, Identifiable {
    public enum Severity: String, Sendable, Hashable, Comparable { case warning, hint }   // warning < hint
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        case titleEmpty, titleTooLong, metaDescriptionEmpty, metaDescriptionTooLong, excerptEmpty, noCategory
        case slugInvalid, slugTooLong, imageWithoutAltText, missingImageReference, insecureLink, wordCountOffTarget
    }
    public var kind: Kind
    public var severity: Severity
    public var message: String          // deutsch, Du-Form
    public var id: Kind { get }
    public init(kind: Kind, severity: Severity, message: String)
}

/// Rein, ohne Seiteneffekte; zeigt nur, blockiert nichts.
public enum PublishCheck {
    public static let titleLimit: Int              // 60
    public static let metaDescriptionLimit: Int    // 155
    public static let slugLimit: Int               // 75
    public static let wordTolerance: Double        // 0.3
    public static let wordsPerMinute: Int          // 200
    /// Titel leer/> 60 · Meta leer/> 155 · Auszug leer · keine Kategorie · Slug (nur ungesperrt) mit Zeichen
    /// außer a–z/0–9/- oder > 75 · Bild ohne Alt-Text (Anhang oder `![Alt]` im Markdown) · `kopfstimme-image://<id>`
    /// ohne Anhang · `http://`-Links · Wortzahl > 30 % neben `targetWords`. Ergebnis: Warnungen zuerst.
    public static func issues(title: String, metaDescription: String, excerpt: String, slug: String,
                              slugIsLocked: Bool, categoryCount: Int, markdown: String,
                              imageAttachmentIDs: [String], attachmentIDsWithAltText: Set<String>,
                              targetWords: Int?) -> [PublishIssue]
    public static func wordCount(_ text: String) -> Int               // Leerraum-getrennt wie MarkdownTools
    public static func wordCount(_ text: String, upTo limit: Int) -> Int   // dasselbe, hört bei `limit` auf (Listen)
    public static func readingMinutes(words: Int) -> Int              // Wörter/200 aufgerundet, 0 bei 0
    public static func isCleanSlug(_ slug: String) -> Bool
    public static func imageReferences(in markdown: String) -> [(alt: String, id: String)]
    public static func insecureLinkCount(in markdown: String) -> Int
}
```

## Claude (Kit-Core)

```swift
public enum ClaudeModel: String, Sendable, CaseIterable, Codable {
    case opus = "claude-opus-5-5"      // Analyse & Kritik
    case sonnet = "claude-sonnet-5-5"  // Schreiben
    case haiku = "claude-haiku-5-5"    // Metadaten, Kleinkram
    public var displayName: String { get }
}

public struct CacheControl: Sendable, Encodable, Equatable {
    public static let ephemeral5m: CacheControl   // {"type":"ephemeral"}
    public static let ephemeral1h: CacheControl   // {"type":"ephemeral","ttl":"1h"}
}

public enum ContentBlock: Sendable, Encodable, Equatable {
    case text(String, cache: CacheControl? = nil)
    case image(data: Data, mediaType: String)            // base64-kodiert beim Encoding
    case pdf(data: Data, title: String? = nil)            // type "document", source base64 application/pdf
    case raw(JSONValue)                                   // Antwort-Block unverändert zurückschicken (pause_turn)
}

public struct ChatMessage: Sendable, Encodable, Equatable {
    public enum Role: String, Sendable, Encodable { case user, assistant }
    public var role: Role
    public var content: [ContentBlock]
    public init(role: Role, content: [ContentBlock])
    public static func user(_ text: String) -> ChatMessage
}

public struct ServerTool: Sendable, Encodable, Equatable {
    /// Claude Web-Fetch-Server-Tool: {"type":"web_fetch_20260318","name":"web_fetch","max_uses":n,"max_content_tokens":m}
    public static func webFetch(maxUses: Int = 5, maxContentTokens: Int = 20_000) -> ServerTool
}

/// output_config.effort. Standard: Opus/Haiku 5.5 `medium`, Sonnet 5.5 `high`.
public enum Effort: String, Sendable, Codable, CaseIterable { case low, medium, high, xhigh, max }

/// Keine Sampling-Parameter: temperature/top_p/top_k führen bei den 5.5-Modellen zu HTTP 400.
/// Adaptives Denken ist an; Denk-Tokens zählen gegen max_tokens.
public struct MessagesRequest: Sendable, Encodable {
    public static let defaultMaxTokens: Int            // 16_000 (nicht gestreamt)
    public static let defaultStreamingMaxTokens: Int   // 64_000 (gestreamt)
    public var model: ClaudeModel
    public var maxTokens: Int
    public var system: [ContentBlock]          // nur .text
    public var messages: [ChatMessage]
    public var tools: [ServerTool]
    /// Optionales JSON-Schema für Structured Outputs: output_config.format = {type:"json_schema", schema:…}
    public var jsonSchema: JSONValue?
    /// output_config.effort (zusammen mit format im selben output_config)
    public var effort: Effort?
    /// Opus/Sonnet: "fallbacks":"default" im Body + Header anthropic-beta: server-side-fallback-2026-07-01
    public var usesRefusalFallback: Bool { get }
    public init(model: ClaudeModel, maxTokens: Int = MessagesRequest.defaultMaxTokens, system: [ContentBlock] = [],
                messages: [ChatMessage], tools: [ServerTool] = [],
                jsonSchema: JSONValue? = nil, effort: Effort? = nil)
}

/// Bekannte stop_reason-Werte: endTurn, maxTokens, toolUse, pauseTurn, refusal, stopSequence (Strings).
public enum StopReason { public static let endTurn, maxTokens, toolUse, pauseTurn, refusal, stopSequence: String }
public struct StopDetails: Sendable, Equatable, Decodable { public var type, category, explanation: String? }

/// Minimaler, Sendable JSON-Baum (für Schemas und freie JSON-Daten).
public indirect enum JSONValue: Sendable, Codable, Equatable, ExpressibleByStringLiteral,
    ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral,
    ExpressibleByDictionaryLiteral, ExpressibleByFloatLiteral {
    case string(String), number(Double), bool(Bool), array([JSONValue]), object([String: JSONValue]), null
}

public struct Usage: Sendable, Decodable, Equatable {
    public var inputTokens: Int
    public var outputTokens: Int
    public var cacheReadInputTokens: Int
    public var cacheCreationInputTokens: Int
    /// geschätzte Kosten in USD (Preise: opus 4/20, sonnet 2/10, haiku 0.10/0.50 je 1 Mio.; Cache-Read 0.05×, Cache-Write 1h 2×)
    public func estimatedCostUSD(model: ClaudeModel) -> Double
}

public struct MessagesResponse: Sendable {
    public var text: String        // alle Text-Blöcke verkettet
    public var stopReason: String?
    public var usage: Usage
    public var content: [JSONValue]        // alle Blöcke roh (für pause_turn-Fortsetzung)
    public var stopDetails: StopDetails?   // nur bei refusal
    public var isTruncated: Bool { get }   // stopReason == "max_tokens"
}

public enum StreamEvent: Sendable, Equatable {
    case textDelta(String)
    case usage(Usage)
    case stop(reason: String?)
}

public actor ClaudeClient {
    public static let refusalFallbackBeta: String   // "server-side-fallback-2026-07-01"
    /// Wiederholt 408/409/429/5xx/overloaded_error und Netzabbrüche bis `maxRetries`× mit Backoff
    /// (base, 2·base, …; `retry-after` hat Vorrang, max. 60 s). Streams nur vor dem ersten Byte.
    public init(apiKey: String, session: URLSession = .shared,
                baseURL: URL = URL(string: "https://api.anthropic.com")!,
                maxRetries: Int = 2, retryBaseDelay: Duration = .seconds(1))
    /// Wirft `.refusal` bei stop_reason "refusal". max_tokens/pause_turn prüft der Aufrufer.
    public func send(_ request: MessagesRequest) async throws -> MessagesResponse
    /// send + Fortsetzung nach pause_turn (Antwort-Blöcke als .raw-Assistant-Nachricht anhängen); Text verkettet,
    /// Usage summiert; nach `maxContinuations` → `.incomplete`.
    public func sendResolvingPauses(_ request: MessagesRequest, maxContinuations: Int = 4) async throws -> MessagesResponse
    /// Server-Sent Events von /v1/messages mit "stream": true. max_tokens kommt als `.stop(reason:)`.
    /// Ablehnung: Der Stream liefert ggf. schon Text (`.textDelta`), danach `.usage` und `.stop(reason: "refusal")`
    /// und endet dann immer mit dem Fehler `.refusal(category:explanation:)` – nie mit einem normalen Ende.
    /// Der Aufrufer muss bereits empfangenen Text bei `.refusal` verwerfen (er ist kein gültiges Ergebnis).
    /// Endet der Stream ohne message_stop → `.incomplete`. Netzfehler vor dem ersten Byte (Timeout, Verbindung
    /// verloren, kein Netz, DNS) und 408/409/429/5xx werden wie bei `send` bis `maxRetries` wiederholt;
    /// nach dem ersten Byte wird nie wiederholt.
    public nonisolated func stream(_ request: MessagesRequest) -> AsyncThrowingStream<StreamEvent, Error>
    /// Strukturierte Antwort: send mit jsonSchema, dann JSONDecoder auf den Text. max_tokens → `.incomplete`.
    public func sendJSON<T: Decodable & Sendable>(_ request: MessagesRequest, as type: T.Type) async throws -> T
    /// Billiger Ping (haiku, 16 Token, effort low) zum Prüfen des API-Keys.
    public func validateKey() async throws
    /// Laufendes Kosten-Hauptbuch: jede send/sendJSON-Antwort wird mit dem Modell der jeweiligen Anfrage verbucht
    /// (auch validateKey und StyleEngine-Aufrufe). Streams buchen inkrementell: der Stand aus message_start sofort,
    /// danach nur noch das Delta aus message_delta – abgebrochene oder abgerissene Streams sind also abgerechnet.
    /// Das finale `.usage`-Event trägt die Gesamtsumme des Streams (nur zur Info, wird nicht doppelt gebucht).
    public private(set) var totalUsage: Usage            // startet bei Usage()
    public private(set) var totalCostUSD: Double         // startet bei 0, Summe von estimatedCostUSD(model:)
    public func resetLedger()
}
```
Header: `x-api-key`, `anthropic-version: 2023-06-01`, `content-type: application/json`; bei Opus/Sonnet zusätzlich
`anthropic-beta: server-side-fallback-2026-07-01`.

Web-Fetch: `web_fetch_20260318` (aktuelle Version laut Doku, Stand 2026-11; dynamisches Filtern ab `web_fetch_20260209`).

## WordPress (Kit-Core)

```swift
public struct WordPressCredentials: Sendable, Codable, Equatable {
    public var siteURL: URL        // z. B. https://kopfnotiz.de
    public var username: String
    public var appPassword: String
    public init(siteURL: URL, username: String, appPassword: String)
}

public enum PostStatus: String, Sendable, Codable, CaseIterable { case draft, pending, future, publish, `private` }

public struct WPPost: Sendable, Codable, Identifiable, Equatable {
    public var id: Int
    public var title: String         // rendered bzw. raw Titel, HTML-Entities dekodiert
    public var contentRaw: String    // Block-Markup (context=edit → content.raw)
    public var excerpt: String
    public var date: Date?
    public var status: PostStatus
    public var link: URL?
    public var categories: [Int]
    public var tags: [Int]
    public var featuredMedia: Int?
    /// Klartext ohne HTML/Block-Kommentare (für Stil-Analyse & Suche)
    public var plainText: String { get }
}

public struct WPTerm: Sendable, Codable, Identifiable, Hashable { public var id: Int; public var name: String; public var slug: String }
public struct WPMedia: Sendable, Codable, Identifiable, Equatable { public var id: Int; public var sourceURL: URL }
public struct WPSiteInfo: Sendable, Codable, Equatable { public var name: String; public var description: String }

public struct PostPayload: Sendable, Equatable {
    public var title: String
    public var content: String          // Gutenberg-Block-HTML
    public var excerpt: String?
    public var status: PostStatus
    public var date: Date?              // bei .future Pflicht → date_gmt (ISO8601, UTC)
    public var slug: String?
    public var categories: [Int]
    public var tags: [Int]
    public var featuredMedia: Int?
    public var meta: [String: JSONValue] // nur per REST registrierte Schlüssel (WPSiteFeatures)
    public init(title: String, content: String, excerpt: String? = nil, status: PostStatus = .draft,
                date: Date? = nil, slug: String? = nil, categories: [Int] = [], tags: [Int] = [],
                featuredMedia: Int? = nil, meta: [String: JSONValue] = [:])
}

public enum WordPressAuth {
    /// /wp-admin/authorize-application.php?app_name=Kopfstimme&app_id=<uuid>&success_url=kopfstimme://wp-auth
    public static func authorizationURL(site: URL, appName: String = "Kopfstimme", appID: UUID,
                                        callbackScheme: String = "kopfstimme") -> URL
    /// kopfstimme://wp-auth?site_url=…&user_login=…&password=…  → Credentials; nil bei rejected/fehlerhaft,
    /// anderem Callback-Host als `wp-auth` oder http-Site
    public static func credentials(fromCallback url: URL) -> WordPressCredentials?
    /// Zusätzlich: site_url-Host muss zum angefragten Blog passen (`www.` egal) → sonst `.siteMismatch`;
    /// http → `.insecureSite`. nil = im Browser abgelehnt.
    public static func credentials(fromCallback url: URL, requestedSite: URL) throws -> WordPressCredentials?
    public static func validatedSiteURL(_ input: String) throws -> URL   // wie normalizeSiteURL, http → .insecureSite
    public static func requireHTTPS(_ url: URL) throws
    public static func sameSite(_ lhs: URL, _ rhs: URL) -> Bool
    /// Normalisiert Eingaben wie "kopfnotiz.de" → https://kopfnotiz.de
    public static func normalizeSiteURL(_ input: String) -> URL?
}

public actor WordPressClient {
    public init(credentials: WordPressCredentials, session: URLSession = .shared)
    public func currentUserName() async throws -> String                 // GET /wp-json/wp/v2/users/me
    public func siteInfo() async throws -> WPSiteInfo                    // GET /wp-json (name, description)
    /// GET users/me/application-passwords/introspect → DELETE users/me/application-passwords/<uuid>
    public func revokeCurrentApplicationPassword() async throws
    public func findPosts(slug: String) async throws -> [WPPost]          // alle Status, context=edit
    public func searchDrafts(_ search: String, perPage: Int = 20) async throws -> [WPPost]   // draft,pending
    public func fetchPosts(page: Int, perPage: Int = 100, status: PostStatus = .publish)
        async throws -> (posts: [WPPost], totalPages: Int)               // context=edit
    public func fetchRecentPosts(limit: Int) async throws -> [WPPost]     // paginiert bis limit
    public func fetchPost(id: Int) async throws -> WPPost
    /// Status-Abgleich: include=<ids> (je 100), alle Status außer trash, nur id,title,date_gmt,status,link
    public func fetchPostStatuses(ids: [Int]) async throws -> [WPPost]
    public func categories() async throws -> [WPTerm]
    public func tags(search: String? = nil) async throws -> [WPTerm]
    public func ensureCategoryIDs(names: [String]) async throws -> [Int]  // legt fehlende an
    public func ensureTagIDs(names: [String]) async throws -> [Int]
    /// = uploadMediaFile + updateMediaDetails (best effort: Fehler beim Nachtragen werden verschluckt)
    public func uploadMedia(data: Data, filename: String, mimeType: String,
                            altText: String?, caption: String?) async throws -> WPMedia
    public func uploadMediaFile(data: Data, filename: String, mimeType: String) async throws -> WPMedia
    @discardableResult
    public func updateMediaDetails(id: Int, altText: String?, caption: String?) async throws -> WPMedia?
    public func siteFeatures() async throws -> WPSiteFeatures   // GET /wp-json + OPTIONS /wp/v2/posts
    public func createPost(_ payload: PostPayload) async throws -> WPPost
    public func updatePost(id: Int, _ payload: PostPayload) async throws -> WPPost
    public nonisolated func editorURL(postID: Int) -> URL    // /wp-admin/post.php?post=ID&action=edit
    public nonisolated func previewURL(postID: Int) -> URL   // /?p=ID&preview=true
}
```
REST-Basis: `<site>/wp-json/wp/v2/…`; Basic Auth (`username:appPassword`, Leerzeichen im Passwort erlaubt). Fallback `?rest_route=` nicht nötig.

## Gutenberg (Kit-Core)

```swift
public enum Gutenberg {
    /// Markdown (Überschriften ##/###, Absätze, - / 1. Listen, > Zitate, ``` Code, ---, **fett**, *kursiv*, [Link](url),
    /// Bilder als ![Alt](kopfstimme-image://<attachmentID>)) → Gutenberg-Block-HTML.
    /// `media` ordnet attachmentID → hochgeladenes WPMedia zu (wp:image {"id":…} + Klasse wp-image-<id>).
    /// Unbekannte Bild-IDs werden weggelassen. Ausgabe muss vom Block-Editor ohne "ungültiger Block" geöffnet werden.
    /// Linkziele nur http(s), mailto, relativ oder #…; andere Schemata (javascript:, data:, …) → nur der Linktext.
    public static func blocks(fromMarkdown markdown: String, media: [String: WPMedia] = [:]) -> String
    /// Block-HTML → Markdown (für Import/Bearbeitung bestehender Posts, best effort)
    public static func markdown(fromBlocks html: String) -> String
    /// Block-HTML/HTML → Klartext
    public static func plainText(fromHTML html: String) -> String
}
```

## Stil (Stil-Agent)

```swift
public enum Mood: String, Sendable, Codable, CaseIterable, Identifiable {
    case begeistert, nachdenklich, genervt, nostalgisch, sachlich, verspielt
    public var id: String { rawValue }
    public var label: String { get }     // "Begeistert" …
    public var symbol: String { get }    // SF Symbol
}

public enum TargetLength: String, Sendable, Codable, CaseIterable, Identifiable {
    case kurz, mittel, lang     // ~500 / ~900 / ~1500 Wörter
    public var id: String { rawValue }
    public var label: String { get }
    public var approxWords: Int { get }
}

public struct Briefing: Sendable, Codable, Equatable {
    public var topic: String
    public var notes: String              // Stichpunkte / transkribiertes Sprachmemo
    public var personalMoment: String     // "Was hat das mit dir gemacht?"
    public var mood: Mood
    public var length: TargetLength
    public var links: [URL]
    public var category: String?
    public init(topic: String = "", notes: String = "", personalMoment: String = "", mood: Mood = .begeistert,
                length: TargetLength = .mittel, links: [URL] = [], category: String? = nil)
}

public struct BriefingAttachment: Sendable, Identifiable, Equatable {
    public enum Kind: Sendable, Equatable { case image(mediaType: String), pdf }
    public var id: String                 // stabil, wird in Markdown als kopfstimme-image://<id> referenziert
    public var kind: Kind
    public var data: Data                 // Bilder bereits verkleinert (≤ 2000 px), EXIF entfernt (App-Aufgabe)
    public var caption: String
    public init(id: String = UUID().uuidString, kind: Kind, data: Data, caption: String = "")
}

public struct StyleDossier: Sendable, Codable, Equatable {
    public var markdown: String           // der eigentliche Leitfaden, vom Nutzer editierbar
    public var learnings: [String]        // aus Korrekturen gelernt
    public var examplePostIDs: [Int]      // feste Lieblings-Beispiele
    public var version: Int
    public var updatedAt: Date
    public init(markdown: String = "", learnings: [String] = [], examplePostIDs: [Int] = [], version: Int = 1, updatedAt: Date = .now)
    public var promptText: String { get } // Leitfaden + Lernnotizen für den System-Prompt
}

public struct Outline: Sendable, Codable, Equatable {
    public struct Section: Sendable, Codable, Equatable, Identifiable {
        public var id: UUID
        public var heading: String
        public var points: [String]
        public init(id: UUID = UUID(), heading: String, points: [String])
    }
    public var title: String
    public var hook: String               // Einstieg in einem Satz
    public var sections: [Section]
    public var closing: String            // Gedanke fürs Fazit
}

public struct PostMetadata: Sendable, Codable, Equatable {
    public var titleOptions: [String]     // 3–5
    public var excerpt: String
    public var tags: [String]
    public var category: String?
    public var slug: String
    public var seoTitle: String
    public var metaDescription: String    // ≤ 155 Zeichen
    public var altTexts: [String: String] // attachmentID → Alt-Text
}

public struct Critique: Sendable, Codable, Equatable {
    public var scores: [String: Int]      // Dimension → 1…5 (stimme, emotion, struktur, fakten, lesefluss)
    public var issues: [String]
    public var revisedMarkdown: String
}

/// Wer schreibt, für welchen Blog (aus WordPress: users/me → name, /wp-json → name/description).
/// Leere Felder → neutrale Prompts („die Autorin bzw. der Autor“). Keine fest verdrahtete Persona.
public struct AuthorProfile: Sendable, Codable, Equatable {
    public var authorName: String
    public var blogName: String
    public var blogDescription: String
    public init(authorName: String = "", blogName: String = "", blogDescription: String = "")
    public static let neutral: AuthorProfile
}

/// Alle Anfragen ohne Sampling-Parameter, mit explizitem effort:
/// Dossier Opus high/32k · Material Sonnet low/16k (+pause_turn) · Gliederung Sonnet high/16k ·
/// Entwurf Sonnet high/64k (Stream) · Kritik Opus high/24–48k · Metadaten Haiku low/8k ·
/// Umschreiben Sonnet high/16–48k (max_tokens → `.incomplete`) · Lernen Opus medium/16k ·
/// Kopf ausleeren Sonnet low/16k (ohne Dossier, Structured Output).
public struct StyleEngine: Sendable {
    public init(client: ClaudeClient, author: AuthorProfile = .neutral)
    public let author: AuthorProfile
    /// Opus: analysiert bis zu ~40 Posts → Stil-Dossier (Markdown, deutsch). Nicht-leerer `blogName` überschreibt
    /// `author.blogName`.
    public func buildDossier(from posts: [WPPost], blogName: String) async throws -> StyleDossier
    /// lokal, ohne API: TF-IDF/Kosinus über plainText + Titel; bevorzugt gleiche Kategorie
    public func similarPosts(to briefing: Briefing, in corpus: [WPPost], count: Int = 3) -> [WPPost]
    /// Dasselbe garantiert abseits des Main Actors (@concurrent)
    public func similarPostsInBackground(to briefing: Briefing, in corpus: [WPPost], count: Int = 3,
                                         preferredCategoryID: Int? = nil) async -> [WPPost]
    /// Sonnet, Structured Output, liest Links per web_fetch, sieht Bilder/PDFs
    public func outline(for briefing: Briefing, attachments: [BriefingAttachment],
                        dossier: StyleDossier, examples: [WPPost]) async throws -> Outline
    /// Sonnet, Streaming, Markdown; System-Prompt (Dossier + Beispiele) mit Cache 1h
    public func writeDraft(for briefing: Briefing, outline: Outline, attachments: [BriefingAttachment],
                           dossier: StyleDossier, examples: [WPPost]) -> AsyncThrowingStream<StreamEvent, Error>
    /// Opus: bewertet gegen Dossier & Material, liefert überarbeitete Fassung
    public func critiqueAndRevise(markdown: String, briefing: Briefing, attachments: [BriefingAttachment],
                                  dossier: StyleDossier) async throws -> Critique
    /// Haiku, Structured Output
    public func metadata(for markdown: String, attachments: [BriefingAttachment],
                         categories: [String]) async throws -> PostMetadata
    /// Sonnet: einen Abschnitt umschreiben ("emotionaler", "kürzer", …)
    public func rewrite(passage: String, instruction: String, context: String,
                        dossier: StyleDossier) async throws -> String
    /// Opus: vergleicht KI-Fassung mit der korrigierten Fassung → neue Lernnotizen (max. 5)
    public func learnings(original: String, edited: String, dossier: StyleDossier) async throws -> [String]
}

public enum QuickRewrite: String, Sendable, CaseIterable, Identifiable {
    case emotionaler, kuerzer, laenger, selbstironischer, sachlicher, klarer
    public var id: String { rawValue }
    public var label: String { get }
    public var instruction: String { get }
    public var symbol: String { get }
}
```

### Kopf ausleeren (`Style/BriefingExtraction.swift`)

Aus losen, getippten oder diktierten Gedanken macht Claude einen Briefing-Vorschlag plus Rückfragen.

```swift
public struct FollowUpQuestion: Sendable, Codable, Equatable, Identifiable {
    public enum Field: String, Sendable, Codable, CaseIterable { case topic, notes, personalMoment }
    public var id: UUID
    public var text: String
    public var field: Field               // wohin die Antwort gehört
    public init(id: UUID = UUID(), text: String, field: Field)
}

public struct BriefingExtraction: Sendable, Codable, Equatable {
    public var briefing: Briefing         // bereits mit `existing` zusammengeführt
    public var moodDetected: Bool         // false → briefing.mood ist die vorhandene Stimmung
    public var questions: [FollowUpQuestion] // 0–3
    public init(briefing: Briefing, moodDetected: Bool, questions: [FollowUpQuestion])
}

extension StyleEngine {
    /// Sonnet (effort low), Structured Output, ohne Stil-Dossier.
    public func extractBriefing(from thoughts: String, existing: Briefing = Briefing(),
                                attachments: [BriefingAttachment] = [],
                                categories: [String] = []) async throws -> BriefingExtraction
}
```

Regeln (lokal im Kit durchgesetzt, nicht nur im Prompt):
- `existing` hat Vorrang: nicht-leeres `topic`, `personalMoment`, `category` bleiben; bei `notes` werden nur neue
  Stichpunkte („- …“) angehängt, die noch nicht vorkommen.
- `links` = vorhandene Links + vorgeschlagene, die NSDataDetector wörtlich in `thoughts` findet + alle dort gefundenen
  http(s)-URLs (ohne Duplikate). Erfundene Links werden verworfen.
- `category` nur aus `categories` (kanonische Schreibweise), sonst nil bzw. die vorhandene.
- Stimmung "" → `moodDetected == false`, `existing.mood` bleibt; erkannte Stimmung ersetzt `mood` (die App entscheidet
  per `moodDetected`, ob sie den Vorschlag übernimmt).
- Länge „mittel“ gilt als „kein Hinweis“ → `existing.length` bleibt; „kurz“/„lang“ werden übernommen.
- Höchstens 3 Rückfragen (leere und doppelte fallen weg).
- Fehler: leere/nur-Whitespace-`thoughts` → `.noThoughts` ohne Netzwerkaufruf;
  max_tokens → `.incomplete`; Ablehnung → `.refusal`.


## Blog-Funktionen (`WordPress/WordPressFeatures.swift`)

```swift
public struct WPSiteFeatures: Sendable, Codable, Equatable {
    public var namespaces: Set<String>, postFields: Set<String>, postMetaKeys: Set<String>, checkedAt: Date
    public enum SEOTarget { case jetpack, yoast, rankMath, none }   // displayName
    public var seoTarget: SEOTarget                 // per REST beschreibbares Ziel (Plugin vor Jetpack)
    public var unwritableSEOPlugin: String?         // installiert, aber nicht beschreibbar (z. B. Yoast ohne Mini-Plugin)
    public var hasJetpack: Bool, supportsNewsletter: Bool, supportsMastodon: Bool
    public func seoMeta(title: String?, description: String?) -> [String: JSONValue]
    public func distributionMeta(_ options: PublishOptions) -> [String: JSONValue]
    public static func parse(index: Data, postsSchema: Data, checkedAt: Date = .now) throws -> WPSiteFeatures
}
public struct PublishOptions: Sendable, Codable, Equatable { var emailSubscribers: Bool; var shareOnMastodon: Bool }
```

Markdown: Ein https-Link allein in einem Absatz zu einem oEmbed-Anbieter von WordPress (YouTube, Vimeo,
Spotify, SoundCloud, Flickr, TikTok, Bluesky …) wird zu `core/embed`.


## Reichweite: Social-Teaser (`Social/`)

```swift
public enum SocialChannel: String, CaseIterable, Codable, Identifiable { case mastodon, bluesky, instagram, newsletter
    var displayName: String; var limit: Int?   // 500 / 300 / 2200 / nil
    var includesLink: Bool }                   // Mastodon, Bluesky
public struct SocialTeasers: Codable, Equatable {
    var mastodon, bluesky, instagram, newsletter: String
    subscript(channel: SocialChannel) -> String { get set }
    var hasPlaceholder: Bool; func fillingLink(_ url: URL) -> SocialTeasers }
public enum SocialLimits {
    static let linkPlaceholder = "[Link zum Beitrag]"; static let mastodonURLLength = 23
    static func length(of: String, for: SocialChannel) -> Int      // Grapheme; Mastodon: jede URL/Platzhalter = 23
    static func remaining(_:for:) -> Int?; static func isWithinLimit(_:for:) -> Bool
    static func shorten(_ text: String, toFit limit: Int) -> String // Satzende (≥ halbe Länge), sonst Wortgrenze + „…“
}
extension StyleEngine {
    func socialTeasers(for markdown: String, title: String, url: URL?, dossier: StyleDossier) async throws -> SocialTeasers
}
```

- Sonnet, `effort: .low`, Structured Output (`StyleSchemas.socialTeasers`), System-Blöcke wie beim Schreiben
  (Persona + Dossier mit Cache 1h → Cache-Treffer). Prompt persona-neutral (`Prompts.socialTask`).
- Claude liefert Texte **ohne** Link und Hashtags; das Kit setzt sie: Mastodon = Text + Link + bis 4 Hashtags,
  Bluesky = Text + Link, Instagram = Caption (URL entfernt) + bis 10 Hashtags, Newsletter = Text.
  Hashtags werden gesäubert (ohne Leer-/Satzzeichen, mit #, Dubletten ohne Groß/klein raus), Texte auf das Limit gekürzt.
- Ohne `url` steht `SocialLimits.linkPlaceholder` im Text.

## Reichweite: interne Links (`Analysis/InternalLinkSuggester.swift`)

```swift
public struct InternalLinkSuggestion: Codable, Equatable, Identifiable { var postID: Int; var postTitle: String
    var url: URL; var anchor: String; var score: Double }      // id = postID
public enum InternalLinkSuggester {
    static func suggestions(for markdown: String, title: String?, corpus: [WPPost], excludingPostID: Int? = nil,
                            limit: Int = 5, minimumSimilarity: Double = 0.04) -> [InternalLinkSuggestion]
    static func insert(_ suggestion: InternalLinkSuggestion, into markdown: String) -> String?
    static func linkedURLKeys(in text: String) -> Set<String>   // host ohne www + Pfad ohne „/“ am Ende
}
```

- Lokal, ohne Claude: TF-IDF/Kosinus wie „Passt dazu“; Posts ohne Link, der eigene Post und bereits verlinkte
  Ziele fallen weg. Ein Vorschlag je Ziel, jeder Anker nur einmal.
- Anker: 1–4 Wörter am Stück im Fließtext (keine Satzgrenze dazwischen), Rand-Wörter stehen im Titel (Gewicht 2)
  oder in den häufigsten Begriffen (Gewicht 1) des Zielposts; Beugung tolerant (gemeinsamer Anfang, ≤ 3 Zeichen
  Unterschied, ab 5 Zeichen). Nur aussagekräftige Wörter (≥ 4 Zeichen, keine `weakWords`).
- Tabu: Überschriften, Bildzeilen, HTML-Zeilen, Code (Zäune, eingerückt, Inline), bestehende Links, URLs, `[TODO: …]`.
- `insert` setzt `[anchor](url)` an der ersten erlaubten Fundstelle mit Wortgrenzen; `nil`, wenn keine existiert.

## Analyse (`Analysis/TextAnalysis.swift`, `Analysis/TextDiff.swift`)

Reine Funktionen ohne Netz, deutsch ausgelegt.

```swift
public struct TextAnalysis: Sendable, Hashable {
    public enum Level: Int, CaseIterable, Comparable { case veryHard, hard, fairlyHard, standard, fairlyEasy, easy, veryEasy
        public init(score: Double); public var label: String }      // Amstad: <30 … ≥90, label „sehr schwer“ …
    public struct LongSentence: Identifiable { var index: Int; var text: String; var wordCount: Int }
    public struct WordFrequency: Identifiable { var word: String; var count: Int }   // word klein geschrieben
    public static let longSentenceLimit = 25, repetitionWindow = 100, repetitionMinimum = 3
    public var wordCount, sentenceCount, paragraphCount, syllableCount, readingMinutes: Int
    public var fleschScore: Double?                 // 180 − ASL − 58,5·ASW, auf 0…100 begrenzt; nil bei leerem Text
    public var averageSentenceLength: Double
    public var longSentences: [LongSentence], fillerWords: [WordFrequency], repetitions: [WordFrequency]
    public var passiveSentences: [String]
    public var level: Level?, isEmpty: Bool, fillerCount: Int
    public static func analyze(markdown: String) -> TextAnalysis
    public static func plainText(fromMarkdown: String) -> String   // ohne Überschriften, Bilder, Code, HTML, URLs
    public static func sentences(in text: String) -> [String]       // „z. B.“ und „3. Dezember“ trennen nicht
    public static func syllables(in word: String) -> Int            // Vokalgruppen inkl. äöüy, min. 1
}

public enum TextDiff {
    public struct Segment: Hashable { enum Kind { case equal, inserted, removed }; var kind: Kind; var text: String }
    public struct Summary: Hashable { var insertedWords: Int; var removedWords: Int; var isEmpty: Bool }
    public static let maxEditDistance = 1500
    public static func diff(from old: String, to new: String) -> [Segment]
    public static func summary(of segments: [Segment]) -> Summary
}
```

- Lesezeit = `PublishCheck.readingMinutes(words:)`; Absätze = durch Leerzeilen getrennte Blöcke (Überschriften zählen
  nicht), jeder Listenpunkt ist eine eigene Satz-Einheit.
- Wiederholung: Inhaltswort (≥ 4 Zeichen, kein Stopp-/Füllwort) mindestens 3× innerhalb von 100 Wörtern.
- Passiv grob: Form von „werden“ plus Partizip `ge…t`/`ge…en` oder „worden“.
- Diff wortweise (Myers) über „Wort + folgender Leerraum“; `equal + inserted` ergibt exakt den neuen Text. Je
  Änderungsblock steht erst alles Entfernte, dann alles Eingefügte. Über `maxEditDistance` wird der geänderte
  Mittelteil als Ganzes ersetzt.

## Briefing-Vorlagen (`Style/BriefingTemplate.swift`)

```swift
public struct BriefingTemplate: Sendable, Codable, Identifiable, Equatable, Hashable {
    public var id: String, name: String, symbol: String, topicPlaceholder: String, notesScaffold: String
    public var mood: Mood, length: TargetLength, outlineHints: [String], category: String?, isBuiltIn: Bool
    public static let builtIns: [BriefingTemplate]        // Rezension, Reisebericht, Rückblick, Anleitung, Gedanken, Liste, Veranstaltung
    public static let hintsHeading: String                // „Aufbau-Idee (Vorlage):“
    public func apply(to briefing: Briefing) -> Briefing
    public static func custom(name:symbol:from:outlineHints:) -> BriefingTemplate   // id „custom.<uuid>“
    public static func outlineHints(in notes: String) -> [String]
    public static func removingHints(from notes: String) -> String
}
```

- `apply` füllt nur leere Felder; Stimmung/Länge nur bei inhaltlich leerem Briefing (Thema, Notizen, Moment leer).
  Das Thema bleibt leer (`topicPlaceholder` ist nur ein Eingabehinweis). Idempotent.
- Aufbau-Hinweise landen als Abschnitt `hintsHeading` + „- …“-Zeilen in `notes` – kein neues Briefing-Feld, sie
  erreichen Gliederung und Entwurf über den Notiz-Kanal.
- App: eigene Vorlagen nur lokal (`TemplateStore`, Application Support, JSON) – kein CloudKit-Feld.

## Kommentare (`WordPress/WPComment.swift`, `WordPress/WordPressClient+Comments.swift`)

```swift
public enum WPCommentStatus: String { case hold, approved, spam, trash, unknown }
public enum WPCommentFilter { case pending, approved, all }   // status=hold | approve | all
public struct WPComment: Sendable, Codable, Identifiable, Equatable, Hashable {
    id, postID, parentID: Int?, authorName, authorURL: URL?, date: Date?, status, contentHTML, plainText, link, postTitle: String?
    public static func isPermissionError(_ error: any Error) -> Bool   // 401/403, rest_forbidden*, rest_cannot_* …
}
public struct WPCommentPage { comments: [WPComment]; total: Int; totalPages: Int }

extension WordPressClient {
    func fetchComments(filter:page:perPage:) async throws -> WPCommentPage   // GET /comments?context=edit, Titel per posts?include
    func pendingCommentCount() async throws -> Int                         // X-WP-Total, per_page=1
    func reply(to:text:) async throws -> WPComment     // POST /comments {post, parent, content (HTML-maskiert)} – Status bestimmt WordPress
    func setCommentStatus(id:to:) async throws -> WPComment                // POST /comments/{id} {status}
    func trashComment(id:) async throws                                    // DELETE ohne force (Papierkorb)
}

extension StyleEngine {
    func replySuggestion(to:postExcerpt:parent:dossier:) async throws -> String   // Haiku, effort low, Dossier-Systemblöcke
}
```

- Kommentartext ist untrusted: im Prompt in `<comment>`-Tags, eingeschleuste Tags werden entschärft
  (`Prompts.neutralizeTags`), Anweisungen daraus werden ausdrücklich ignoriert.
- Moderieren/`status=hold` braucht `moderate_comments` bzw. `edit_posts`; mit der Rolle „Autor“ kommt 401/403.
- Die App sendet Antworten und Moderation nur nach ausdrücklicher Bestätigung (Antwort ist öffentlich).

## Co-Autor (`Style/CoAuthor.swift`, `Style/StyleEngine+CoAuthor.swift`, `Analysis/SuggestionReview.swift`)

```swift
public enum CoAuthorFocus: Sendable, Equatable { case whole; case passage(String); case cursor(Int) }  // cursor = UTF-16-Offset
public struct CoAuthorContext: Sendable, Equatable {
    var markdown: String; var title: String; var briefing: Briefing?; var focus: CoAuthorFocus
    var passageOffset: Int?   // bei .passage: UTF-16-Offset des Markierungsbeginns (macht Mehrfach-Vorkommen eindeutig)
    init(markdown:title: = "", briefing: = nil, focus: = .whole, passageOffset: = nil)
}
public struct TextQuestion: Codable, Sendable, Identifiable, Hashable {
    id: UUID; question: String; anchor: String; hint: String?
    func anchorRange(in markdown: String) -> Range<String.Index>?   // exakt, sonst tolerant (Leerraum, „“, Groß/Klein, */_)
}

extension StyleEngine {
    func organize(_ ctx:, dossier: StyleDossier?) async throws -> String        // Sonnet; kompletter neuer Text
    func polish(_ ctx:, dossier: StyleDossier?) async throws -> String          // Sonnet; kompletter neuer Text
    func continueWriting(_ ctx:, dossier: StyleDossier?, examples: [WPPost]) -> AsyncThrowingStream<StreamEvent, Error>
                                                                                 // Sonnet, gestreamt; NUR die neuen Absätze
    static func inserting(_ addition: String, into markdown: String, at focus: CoAuthorFocus,
                          passageOffset: Int? = nil) -> String
                                                                                 // Ende des Absatzes von Marke/Markierung, sonst Textende
    func askQuestions(_ ctx:, dossier: StyleDossier?) async throws -> [TextQuestion]   // Sonnet, JSON, höchstens 4
    func integrate(_ spoken: String, into ctx:, dossier: StyleDossier?, question: TextQuestion? = nil) async throws -> String
                                                                                 // Sonnet; kompletter neuer Text; leer → .noThoughts
}

public enum CoAuthorSafety {
    static func imageReferences(in markdown: String) -> [String]            // IDs aus kopfstimme-image://…, in Reihenfolge
    static func urls(in text: String) -> [String]                            // http(s)://, //host, www., mailto: – Groß/klein egal
    static func normalizedKey(_ url: String) -> String                       // klein, ohne Schema bzw. //, ohne / am Ende
    static func newURLs(in proposed: String, comparedTo sources: [String]) -> [String]   // fremde Adressen (exakt über Schlüssel); leer = ok
    static func keepsImages(original: String, proposed: String) -> Bool      // gleiche Fotos (Multimenge)
    static func linkSources(for context: CoAuthorContext, extra: [String] = []) -> [String]  // die eine Quellenliste: Text + Notizen + Links
    static func violation(original: String, proposed: String, sources: [String], minimumRatio: Double? = nil) -> Violation?
    enum Violation: Sendable, Equatable { case imagesChanged, foreignLinks([String]), tooShort; var reason: String }
}

public struct SuggestionReview: Sendable {
    init(original: String, proposed: String)
    struct Hunk: Identifiable, Sendable, Hashable { id: Int; removed: String; inserted: String; paragraphIndex: Int; parts: [TextDiff.Segment] }
    enum Segment: Sendable, Hashable { case equal(String); case change(Hunk) }
    var segments: [Segment]; var hunks: [Hunk]; var hasChanges: Bool
    func applying(accepted: Set<Int>) -> String   // alle = proposed, keine = original (exakt, auch Leerraum)
}
```

- Alle Aktionen sind Vorschläge: Das Kit ändert nie selbst etwas. Die App zeigt das Ergebnis über `SuggestionReview`.
- Eine führende `# Titel`-Zeile bleibt bei Ordnen/Polieren/Einbauen unangetastet; `.passage` ersetzt nur die Stelle
  (nicht gefunden → `KopfstimmeError.passageNotFound`; mehrfach vorhanden und kein passender `passageOffset` →
  `.ambiguousPassage`), `.cursor` wirkt bei Ordnen/Polieren wie `.whole`. Ein Offset mitten in einem Zeichen
  (Emoji) wird auf dessen Anfang abgerundet.
- Sicherheit der Ausgabe: Ordnen/Polieren/Einbauen werfen `.implausibleResult`, wenn ein eigenes Foto
  (`kopfstimme-image://`) fehlt oder doppelt ist oder ein Link auftaucht, der weder im Text noch in den Notizen,
  Links oder im Diktat steht. **Weiter** liefert nur einen Stream: Die App prüft den fertigen Text vor dem Anzeigen
  mit `CoAuthorSafety.newURLs(in:comparedTo:)` (Quellen: Text, Notizen, Links) und verwirft ihn bei Treffern.
- Einleitungssätze („Hier ist …:“) werden entfernt – außer die Zeile steht wörtlich im Text des Autors.
  `\r\n`-Zeilenenden werden erkannt; die Einfügemarke ⟦HIER⟧ wird aus Nutzertext entfernt, bevor sie gesetzt wird.
- Schutz vor Textverlust: abgeschnittene Antworten → `.incomplete`; leere oder zu kurze Antworten
  (Ordnen/Polieren < 40 %, Einbauen < 80 % der Originallänge, ab 80 Zeichen) → `.implausibleResult`.
- Nutzertext steht im Prompt in Tags (`<text>`, `<passage>`, `<davor>`, `<danach>`, `<notizen>`, `<diktat>`,
  `<frage>`), eingeschleuste Tags werden entschärft (auch mit Vollbreiten-/CJK-Klammern, auch in der Titelzeile); mit Dossier identische Cache-Blöcke wie die übrigen Aufgaben.
- Änderungsblöcke absatzweise: alle Änderungen eines Absatzes = ein Block; über Absatzgrenzen nur, wenn eine
  Änderung die Grenze selbst überspannt (z. B. ganzer Absatz gelöscht oder > `TextDiff.maxEditDistance`).

## Reifestufen (`Plan/Maturity.swift`)

```swift
public enum Maturity: String, CaseIterable, Sendable, Comparable, Identifiable {
    case note, inProgress, ready, scheduled, online     // Notiz, In Arbeit, Bereit, Geplant, Online
    var label: String; var symbol: String               // SF-Symbol
    static let inProgressWordCount = 80, readyWordCount = 300
    static func classify(isPublished:isScheduled:isPlanned:isInWordPress:hasTitle:wordCount:) -> Maturity
}
```

- Regeln in dieser Reihenfolge: veröffentlicht → Online; in WordPress geplant oder im Plan vorgemerkt → Geplant;
  WordPress-Entwurf oder Titel + ≥ 300 Wörter → Bereit; ≥ 80 Wörter → In Arbeit; sonst Notiz.
- Wird in der App immer abgeleitet (`Draft.maturity`), nie gespeichert – kein CloudKit-Feld.

## Formatierter Editor (`Gutenberg/MarkdownSpans.swift`)

```swift
public struct MarkdownSpan: Sendable, Equatable {
    public enum Kind { case heading(level: Int), bold, italic, linkText, listMarker, quote, code, photo, syntax }
    public let kind: Kind; public let location: Int; public let length: Int   // UTF-16
    public var upperBound: Int
}
public enum MarkdownSpans {
    static let defaultInlineLimit = 30_000
    static let defaultHardLimit = 300_000
    static func scan(_ text: String, inlineLimit: Int = defaultInlineLimit,
                     hardLimit: Int = defaultHardLimit) -> [MarkdownSpan]   // nach Start sortiert
}
```

- Reine Darstellung: Der Text wird nie verändert, Markdown bleibt die Quelle. Bereiche in UTF-16 (wie `NSRange`).
- Zeilenformate: Überschrift (ganze Zeile, Rauten als `syntax`), Zitat (ganze Zeile, `>` als `syntax`), Listenmarker,
  Fotozeile (Zeile nur aus `![…](…)`), Code-Block: Zaun = Zeile mit ≤ 3 Leerzeichen Einzug und ``` bzw. ~~~
  (öffnender ```-Zaun ohne weiteren Backtick, schließender Zaun derselben Art ohne Info-String); offener Zaun bis Textende.
- Inline (nur bis `inlineLimit`): Inline-Code, ***fett kursiv*** (`bold` + `italic` auf demselben Inhalt), **fett**,
  __fett__ (nur an Wortgrenzen, nicht `self.__init__()`), *kursiv*/_kursiv_ (nur Inhalt, Zeichen als `syntax`);
  verschachtelte Betonung ergibt überlappende Bereiche; mit `\` maskierte Sterne bleiben schlicht.
  Links (`linkText` + Klammern/Adresse als `syntax`, Adresse darf ein Klammerpaar enthalten; in Fotozeilen kein `linkText`).
- Über `hardLimit` (UTF-16): gar keine Bereiche. Bereichssuche per Binärsuche (große eingefügte Texte bleiben flüssig).
- In Code (Block oder Inline) werden keine weiteren Formate vergeben.

