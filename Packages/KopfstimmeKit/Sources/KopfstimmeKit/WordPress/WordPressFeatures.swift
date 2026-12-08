import Foundation

/// Was ein Blog per REST annimmt: Namensräume aus `/wp-json` und die beschreibbaren Post-Felder samt
/// Meta-Schlüsseln (Schema aus `OPTIONS /wp/v2/posts`).
///
/// Wichtig: Unbekannte Meta-Schlüssel verwirft WordPress **kommentarlos**. Deshalb schickt Kopfstimme nur
/// Felder, die der Blog tatsächlich registriert hat – etwa Jetpack-SEO statt Yoast, wenn kein Yoast läuft.
public struct WPSiteFeatures: Sendable, Codable, Equatable {
    public var namespaces: Set<String>
    public var postFields: Set<String>
    public var postMetaKeys: Set<String>
    public var checkedAt: Date

    public init(namespaces: Set<String>, postFields: Set<String>, postMetaKeys: Set<String>, checkedAt: Date = .now) {
        self.namespaces = namespaces
        self.postFields = postFields
        self.postMetaKeys = postMetaKeys
        self.checkedAt = checkedAt
    }

    // MARK: SEO

    /// Wohin SEO-Titel und Meta-Beschreibung gehen.
    public enum SEOTarget: String, Sendable, Codable {
        case jetpack, yoast, rankMath, none

        public var displayName: String {
            switch self {
            case .jetpack: "Jetpack SEO"
            case .yoast: "Yoast SEO"
            case .rankMath: "Rank Math"
            case .none: "–"
            }
        }
    }

    static let jetpackTitleKey = "jetpack_seo_html_title"
    static let jetpackDescriptionKey = "advanced_seo_description"
    static let yoastTitleKey = "_yoast_wpseo_title"
    static let yoastDescriptionKey = "_yoast_wpseo_metadesc"
    static let rankMathTitleKey = "rank_math_title"
    static let rankMathDescriptionKey = "rank_math_description"

    /// Das SEO-Ziel, das per REST beschreibbar ist. Ein installiertes SEO-Plugin hat Vorrang vor Jetpack,
    /// weil es dann die Meta-Tags ausgibt.
    public var seoTarget: SEOTarget {
        if postMetaKeys.contains(Self.yoastDescriptionKey) || postMetaKeys.contains(Self.yoastTitleKey) { return .yoast }
        if postMetaKeys.contains(Self.rankMathDescriptionKey) || postMetaKeys.contains(Self.rankMathTitleKey) { return .rankMath }
        if postMetaKeys.contains(Self.jetpackDescriptionKey) || postMetaKeys.contains(Self.jetpackTitleKey) { return .jetpack }
        return .none
    }

    /// Ein SEO-Plugin ist installiert, nimmt per REST aber nichts an (z. B. Yoast ohne Mini-Plugin).
    public var unwritableSEOPlugin: String? {
        guard seoTarget == .none || seoTarget == .jetpack else { return nil }
        let known: [(String, String)] = [
            ("yoast/v1", "Yoast SEO"), ("rankmath/v1", "Rank Math"),
            ("aioseo/v1", "All in One SEO"), ("seopress/v1", "SEOPress"),
        ]
        return known.first { namespaces.contains($0.0) }?.1
    }

    /// Meta-Felder für SEO-Titel und -Beschreibung – nur Schlüssel, die der Blog registriert hat.
    public func seoMeta(title: String?, description: String?) -> [String: JSONValue] {
        let cleanTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cleanDescription = description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pairs: [(title: String, description: String)]
        switch seoTarget {
        case .yoast: pairs = [(Self.yoastTitleKey, Self.yoastDescriptionKey)]
        case .rankMath: pairs = [(Self.rankMathTitleKey, Self.rankMathDescriptionKey)]
        case .jetpack: pairs = [(Self.jetpackTitleKey, Self.jetpackDescriptionKey)]
        case .none: pairs = []
        }
        var meta: [String: JSONValue] = [:]
        for pair in pairs {
            if !cleanTitle.isEmpty, postMetaKeys.contains(pair.title) { meta[pair.title] = .string(cleanTitle) }
            if !cleanDescription.isEmpty, postMetaKeys.contains(pair.description) {
                meta[pair.description] = .string(cleanDescription)
            }
        }
        return meta
    }

    // MARK: Verbreitung

    static let newsletterSkipKey = "_jetpack_dont_email_post_to_subs"
    static let mastodonKey = "_share_on_mastodon"

    public var hasJetpack: Bool { namespaces.contains("jetpack/v4") }

    /// Jetpack-Newsletter: Ob der Post beim Erscheinen an Abonnenten gemailt wird, lässt sich je Post steuern.
    public var supportsNewsletter: Bool { postMetaKeys.contains(Self.newsletterSkipKey) }

    /// Plugin „Share on Mastodon“: teilt beim Erscheinen, wenn `_share_on_mastodon` = "1".
    public var supportsMastodon: Bool { postMetaKeys.contains(Self.mastodonKey) }

    /// Meta-Felder für Newsletter und Mastodon. Nur beim ersten Erscheinen bzw. vorher setzen –
    /// die Mail geht einmal raus, wenn der Post live geht.
    public func distributionMeta(_ options: PublishOptions) -> [String: JSONValue] {
        var meta: [String: JSONValue] = [:]
        if supportsNewsletter { meta[Self.newsletterSkipKey] = .bool(!options.emailSubscribers) }
        if supportsMastodon { meta[Self.mastodonKey] = .string(options.shareOnMastodon ? "1" : "0") }
        return meta
    }

    // MARK: Einlesen

    /// Liest die REST-Antworten: `GET /wp-json?_fields=namespaces` und `OPTIONS /wp/v2/posts`.
    public static func parse(index: Data, postsSchema: Data, checkedAt: Date = .now) throws -> WPSiteFeatures {
        let decoder = JSONDecoder()
        let root: JSONValue
        let options: JSONValue
        do {
            root = try decoder.decode(JSONValue.self, from: index)
            options = try decoder.decode(JSONValue.self, from: postsSchema)
        } catch {
            throw KopfstimmeError.decoding("Blog-Funktionen: \(error.localizedDescription)")
        }
        var namespaces: Set<String> = []
        if case .object(let object) = root, case .array(let list)? = object["namespaces"] {
            for case .string(let name) in list { namespaces.insert(name) }
        }
        var fields: Set<String> = []
        var metaKeys: Set<String> = []
        if case .object(let object) = options,
           case .object(let schema)? = object["schema"],
           case .object(let properties)? = schema["properties"] {
            fields = Set(properties.keys)
            if case .object(let meta)? = properties["meta"],
               case .object(let metaProperties)? = meta["properties"] {
                metaKeys = Set(metaProperties.keys)
            }
        }
        return WPSiteFeatures(namespaces: namespaces, postFields: fields, postMetaKeys: metaKeys, checkedAt: checkedAt)
    }
}

/// Was beim Veröffentlichen zusätzlich passieren soll (sofern der Blog es kann).
public struct PublishOptions: Sendable, Codable, Equatable {
    /// Jetpack-Newsletter: Post an Abonnenten mailen.
    public var emailSubscribers: Bool
    /// Share on Mastodon: Post auf Mastodon teilen.
    public var shareOnMastodon: Bool

    public init(emailSubscribers: Bool = true, shareOnMastodon: Bool = true) {
        self.emailSubscribers = emailSubscribers
        self.shareOnMastodon = shareOnMastodon
    }
}
