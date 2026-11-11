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
    public var errorDescription: String? { get }   // deutsch, menschenlesbar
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

public struct MessagesRequest: Sendable, Encodable {
    public var model: ClaudeModel
    public var maxTokens: Int
    public var system: [ContentBlock]          // nur .text
    public var messages: [ChatMessage]
    public var tools: [ServerTool]
    public var temperature: Double?
    /// Optionales JSON-Schema für Structured Outputs: output_config.format = {type:"json_schema", schema:…}
    public var jsonSchema: JSONValue?
    public init(model: ClaudeModel, maxTokens: Int = 8_000, system: [ContentBlock] = [],
                messages: [ChatMessage], tools: [ServerTool] = [], temperature: Double? = nil,
                jsonSchema: JSONValue? = nil)
}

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
}

public enum StreamEvent: Sendable, Equatable {
    case textDelta(String)
    case usage(Usage)
    case stop(reason: String?)
}

public actor ClaudeClient {
    public init(apiKey: String, session: URLSession = .shared,
                baseURL: URL = URL(string: "https://api.anthropic.com")!)
    public func send(_ request: MessagesRequest) async throws -> MessagesResponse
    /// Server-Sent Events von /v1/messages mit "stream": true
    public nonisolated func stream(_ request: MessagesRequest) -> AsyncThrowingStream<StreamEvent, Error>
    /// Strukturierte Antwort: send mit jsonSchema, dann JSONDecoder auf den Text.
    public func sendJSON<T: Decodable & Sendable>(_ request: MessagesRequest, as type: T.Type) async throws -> T
    /// Billiger Ping (haiku, 1 Token) zum Prüfen des API-Keys.
    public func validateKey() async throws
    /// Laufendes Kosten-Hauptbuch: jede send/sendJSON-Antwort und das finale .usage-Event von stream
    /// werden mit dem Modell der jeweiligen Anfrage verbucht (auch validateKey und StyleEngine-Aufrufe).
    public private(set) var totalUsage: Usage            // startet bei Usage()
    public private(set) var totalCostUSD: Double         // startet bei 0, Summe von estimatedCostUSD(model:)
    public func resetLedger()
}
```
Header: `x-api-key`, `anthropic-version: 2023-06-01`, `content-type: application/json`.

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
    public var meta: [String: String]   // z. B. Yoast/RankMath, nur wenn per REST freigegeben
    public init(title: String, content: String, excerpt: String? = nil, status: PostStatus = .draft,
                date: Date? = nil, slug: String? = nil, categories: [Int] = [], tags: [Int] = [],
                featuredMedia: Int? = nil, meta: [String: String] = [:])
}

public enum WordPressAuth {
    /// /wp-admin/authorize-application.php?app_name=Kopfstimme&app_id=<uuid>&success_url=kopfstimme://wp-auth
    public static func authorizationURL(site: URL, appName: String = "Kopfstimme", appID: UUID,
                                        callbackScheme: String = "kopfstimme") -> URL
    /// kopfstimme://wp-auth?site_url=…&user_login=…&password=…  → Credentials; nil bei rejected/fehlerhaft
    public static func credentials(fromCallback url: URL) -> WordPressCredentials?
    /// Normalisiert Eingaben wie "kopfnotiz.de" → https://kopfnotiz.de
    public static func normalizeSiteURL(_ input: String) -> URL?
}

public actor WordPressClient {
    public init(credentials: WordPressCredentials, session: URLSession = .shared)
    public func currentUserName() async throws -> String                 // GET /wp-json/wp/v2/users/me
    public func fetchPosts(page: Int, perPage: Int = 100, status: PostStatus = .publish)
        async throws -> (posts: [WPPost], totalPages: Int)               // context=edit
    public func fetchRecentPosts(limit: Int) async throws -> [WPPost]     // paginiert bis limit
    public func fetchPost(id: Int) async throws -> WPPost
    public func categories() async throws -> [WPTerm]
    public func tags(search: String? = nil) async throws -> [WPTerm]
    public func ensureCategoryIDs(names: [String]) async throws -> [Int]  // legt fehlende an
    public func ensureTagIDs(names: [String]) async throws -> [Int]
    public func uploadMedia(data: Data, filename: String, mimeType: String,
                            altText: String?, caption: String?) async throws -> WPMedia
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

public struct StyleEngine: Sendable {
    public init(client: ClaudeClient)
    /// Opus: analysiert bis zu ~40 Posts → Stil-Dossier (Markdown, deutsch)
    public func buildDossier(from posts: [WPPost], blogName: String) async throws -> StyleDossier
    /// lokal, ohne API: TF-IDF/Kosinus über plainText + Titel; bevorzugt gleiche Kategorie
    public func similarPosts(to briefing: Briefing, in corpus: [WPPost], count: Int = 3) -> [WPPost]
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
    /// Opus: vergleicht KI-Fassung mit Patricks korrigierter Fassung → neue Lernnotizen (max. 5)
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
