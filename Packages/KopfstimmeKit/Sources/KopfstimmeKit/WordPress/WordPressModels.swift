import Foundation

public struct WordPressCredentials: Sendable, Codable, Equatable {
    public var siteURL: URL        // z. B. https://kopfnotiz.de
    public var username: String
    public var appPassword: String

    public init(siteURL: URL, username: String, appPassword: String) {
        self.siteURL = siteURL
        self.username = username
        self.appPassword = appPassword
    }
}

public enum PostStatus: String, Sendable, Codable, CaseIterable {
    case draft, pending, future, publish, `private`
}

public struct WPPost: Sendable, Codable, Identifiable, Equatable {
    public var id: Int
    public var title: String         // rendered bzw. raw Titel, HTML-Entities dekodiert
    public var contentRaw: String {  // Block-Markup (context=edit → content.raw)
        didSet { cachedPlainText = nil }
    }
    public var excerpt: String
    public var date: Date?
    public var status: PostStatus
    public var link: URL?
    public var categories: [Int]
    public var tags: [Int]
    public var featuredMedia: Int?
    /// Einmal berechneter Klartext (wird mit dem Korpus-Cache gespeichert).
    var cachedPlainText: String?

    public init(id: Int, title: String, contentRaw: String, excerpt: String = "", date: Date? = nil,
                status: PostStatus = .publish, link: URL? = nil, categories: [Int] = [], tags: [Int] = [],
                featuredMedia: Int? = nil) {
        self.id = id
        self.title = title
        self.contentRaw = contentRaw
        self.excerpt = excerpt
        self.date = date
        self.status = status
        self.link = link
        self.categories = categories
        self.tags = tags
        self.featuredMedia = featuredMedia
        self.cachedPlainText = Gutenberg.plainText(fromHTML: contentRaw)
    }

    /// Klartext ohne HTML/Block-Kommentare (für Stil-Analyse & Suche)
    public var plainText: String { cachedPlainText ?? Gutenberg.plainText(fromHTML: contentRaw) }

    /// Dekodiert einen Post aus der WordPress-REST-Antwort (context=edit oder view).
    public static func fromAPI(_ data: Data) throws -> WPPost {
        do {
            return try JSONDecoder().decode(WPAPIPost.self, from: data).post
        } catch {
            throw KopfstimmeError.decoding("WordPress-Post: \(error.localizedDescription)")
        }
    }

    /// Dekodiert eine Post-Liste aus der WordPress-REST-Antwort.
    public static func listFromAPI(_ data: Data) throws -> [WPPost] {
        do {
            return try JSONDecoder().decode([WPAPIPost].self, from: data).map(\.post)
        } catch {
            throw KopfstimmeError.decoding("WordPress-Posts: \(error.localizedDescription)")
        }
    }
}

public struct WPTerm: Sendable, Codable, Identifiable, Hashable {
    public var id: Int
    public var name: String
    public var slug: String

    public init(id: Int, name: String, slug: String) {
        self.id = id
        self.name = name
        self.slug = slug
    }
}

/// Name und Untertitel des Blogs aus /wp-json.
public struct WPSiteInfo: Sendable, Codable, Equatable {
    public var name: String
    public var description: String
    public init(name: String, description: String) {
        self.name = name
        self.description = description
    }
}

public struct WPMedia: Sendable, Codable, Identifiable, Equatable {
    public var id: Int
    public var sourceURL: URL

    public init(id: Int, sourceURL: URL) {
        self.id = id
        self.sourceURL = sourceURL
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case sourceURL = "source_url"
    }
}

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
    /// Post-Meta – nur Schlüssel, die der Blog per REST registriert hat (siehe `WPSiteFeatures`),
    /// sonst verwirft WordPress sie kommentarlos.
    public var meta: [String: JSONValue]

    public init(title: String, content: String, excerpt: String? = nil, status: PostStatus = .draft,
                date: Date? = nil, slug: String? = nil, categories: [Int] = [], tags: [Int] = [],
                featuredMedia: Int? = nil, meta: [String: JSONValue] = [:]) {
        self.title = title
        self.content = content
        self.excerpt = excerpt
        self.status = status
        self.date = date
        self.slug = slug
        self.categories = categories
        self.tags = tags
        self.featuredMedia = featuredMedia
        self.meta = meta
    }

    /// JSON-Body für POST /posts bzw. /posts/{id}. Nil-/leere Felder werden weggelassen.
    public func requestBody() throws -> Data {
        let body = WPPostBody(
            title: title,
            content: content,
            excerpt: excerpt,
            status: status.rawValue,
            dateGmt: date.map(WPDate.format),
            slug: (slug?.isEmpty ?? true) ? nil : slug,
            categories: categories.isEmpty ? nil : categories,
            tags: tags.isEmpty ? nil : tags,
            featuredMedia: featuredMedia,
            meta: meta.isEmpty ? nil : meta
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(body)
    }
}

// MARK: - Interne API-Formen

struct WPPostBody: Encodable {
    let title: String
    let content: String
    let excerpt: String?
    let status: String
    let dateGmt: String?
    let slug: String?
    let categories: [Int]?
    let tags: [Int]?
    let featuredMedia: Int?
    let meta: [String: JSONValue]?

    enum CodingKeys: String, CodingKey {
        case title, content, excerpt, status
        case dateGmt = "date_gmt"
        case slug, categories, tags
        case featuredMedia = "featured_media"
        case meta
    }
}

struct WPRenderedField: Decodable {
    let raw: String?
    let rendered: String?

    init(from decoder: any Decoder) throws {
        // Manche Plugins liefern einen String statt {raw, rendered}.
        if let single = try? decoder.singleValueContainer(), let string = try? single.decode(String.self) {
            raw = string
            rendered = string
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        raw = try? container.decodeIfPresent(String.self, forKey: .raw)
        rendered = try? container.decodeIfPresent(String.self, forKey: .rendered)
    }

    enum CodingKeys: String, CodingKey { case raw, rendered }

    var preferred: String {
        if let raw, !raw.isEmpty { return raw }
        return rendered ?? ""
    }
}

struct WPAPIPost: Decodable {
    let id: Int
    let title: WPRenderedField?
    let content: WPRenderedField?
    let excerpt: WPRenderedField?
    let dateGmt: String?
    let status: String?
    let link: String?
    let categories: [Int]?
    let tags: [Int]?
    let featuredMedia: Int?

    enum CodingKeys: String, CodingKey {
        case id, title, content, excerpt
        case dateGmt = "date_gmt"
        case status, link, categories, tags
        case featuredMedia = "featured_media"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        title = try? container.decodeIfPresent(WPRenderedField.self, forKey: .title)
        content = try? container.decodeIfPresent(WPRenderedField.self, forKey: .content)
        excerpt = try? container.decodeIfPresent(WPRenderedField.self, forKey: .excerpt)
        dateGmt = try? container.decodeIfPresent(String.self, forKey: .dateGmt)
        status = try? container.decodeIfPresent(String.self, forKey: .status)
        link = try? container.decodeIfPresent(String.self, forKey: .link)
        categories = try? container.decodeIfPresent([Int].self, forKey: .categories)
        tags = try? container.decodeIfPresent([Int].self, forKey: .tags)
        featuredMedia = try? container.decodeIfPresent(Int.self, forKey: .featuredMedia)
    }

    var post: WPPost {
        let rawExcerpt = excerpt?.raw ?? ""
        let excerptText: String
        if !rawExcerpt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            excerptText = HTMLText.decodeEntities(rawExcerpt).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            excerptText = Gutenberg.plainText(fromHTML: excerpt?.rendered ?? "")
        }
        let titleText = HTMLText.decodeEntities(title?.preferred ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return WPPost(
            id: id,
            title: titleText,
            contentRaw: content?.preferred ?? "",
            excerpt: excerptText,
            date: dateGmt.flatMap(WPDate.parse),
            status: status.flatMap(PostStatus.init(rawValue:)) ?? .draft,
            link: link.flatMap { URL(string: $0) },
            categories: categories ?? [],
            tags: tags ?? [],
            featuredMedia: (featuredMedia ?? 0) > 0 ? featuredMedia : nil
        )
    }
}

struct WPAPITerm: Decodable {
    let id: Int
    let name: String?
    let slug: String?

    var term: WPTerm {
        WPTerm(id: id, name: HTMLText.decodeEntities(name ?? ""), slug: slug ?? "")
    }
}

struct WPAPIError: Decodable {
    struct Details: Decodable {
        let status: Int?
        let termId: Int?
        enum CodingKeys: String, CodingKey {
            case status
            case termId = "term_id"
        }
        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            status = try? container.decode(Int.self, forKey: .status)
            termId = try? container.decode(Int.self, forKey: .termId)
        }
    }

    let code: String
    let message: String
    let data: Details?

    enum CodingKeys: String, CodingKey { case code, message, data }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        code = try container.decode(String.self, forKey: .code)
        message = (try? container.decode(String.self, forKey: .message)) ?? ""
        data = try? container.decodeIfPresent(Details.self, forKey: .data)
    }
}

/// WordPress-Datumsformat für date_gmt: "yyyy-MM-dd'T'HH:mm:ss" ohne Zeitzone (UTC).
public enum WPDate {
    static func utcCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
        return calendar
    }

    public static func parse(_ string: String) -> Date? {
        // "2026-10-01T08:00:00" (evtl. mit Zusatz wie ".000Z" – wird ignoriert)
        let characters = Array(string.trimmingCharacters(in: .whitespaces))
        guard characters.count >= 19 else { return nil }
        func number(_ range: Range<Int>) -> Int? { Int(String(characters[range])) }
        guard characters[4] == "-", characters[7] == "-",
              characters[10] == "T" || characters[10] == " ",
              characters[13] == ":", characters[16] == ":",
              let year = number(0..<4), let month = number(5..<7), let day = number(8..<10),
              let hour = number(11..<13), let minute = number(14..<16), let second = number(17..<19)
        else { return nil }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        return utcCalendar().date(from: components)
    }

    public static func format(_ date: Date) -> String {
        let c = utcCalendar().dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d",
                      c.year ?? 1970, c.month ?? 1, c.day ?? 1, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }
}
