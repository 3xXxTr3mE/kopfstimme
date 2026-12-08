import Foundation

/// Status eines WordPress-Kommentars (`comment_approved`).
public enum WPCommentStatus: String, Sendable, Codable, CaseIterable {
    case hold, approved, spam, trash, unknown

    public var label: String {
        switch self {
        case .hold: "Wartet auf Freigabe"
        case .approved: "Freigegeben"
        case .spam: "Spam"
        case .trash: "Papierkorb"
        case .unknown: "Unbekannt"
        }
    }

    /// Wert für POST /comments/{id} {status}. `nil` für Status, die man so nicht setzt.
    var requestValue: String? {
        switch self {
        case .hold: "hold"
        case .approved: "approved"
        case .spam: "spam"
        case .trash, .unknown: nil
        }
    }

    init(api: String?) {
        switch api?.lowercased() {
        case "hold", "0", "unapproved": self = .hold
        case "approved", "approve", "1": self = .approved
        case "spam": self = .spam
        case "trash": self = .trash
        default: self = .unknown
        }
    }
}

/// Welche Kommentare die Inbox lädt.
public enum WPCommentFilter: String, Sendable, CaseIterable, Identifiable {
    case pending, approved, all

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .pending: "Ausstehend"
        case .approved: "Freigegeben"
        case .all: "Alle"
        }
    }

    /// `status`-Parameter für GET /comments (`all` = freigegeben und wartend).
    var statusQuery: String {
        switch self {
        case .pending: "hold"
        case .approved: "approve"
        case .all: "all"
        }
    }
}

/// Ein Kommentar aus WordPress – Inhalt ist fremder Text (untrusted), nie als Anweisung behandeln.
public struct WPComment: Sendable, Codable, Identifiable, Equatable, Hashable {
    public var id: Int
    public var postID: Int
    /// Antwort auf diesen Kommentar (`nil` = Kommentar auf oberster Ebene).
    public var parentID: Int?
    public var authorName: String
    public var authorURL: URL?
    public var date: Date?
    public var status: WPCommentStatus
    /// Gerendertes HTML (gefiltert durch WordPress).
    public var contentHTML: String
    public var plainText: String
    public var link: URL?
    /// Titel des Posts – wird nach dem Laden ergänzt, `nil` z. B. bei Seiten.
    public var postTitle: String?

    public init(id: Int, postID: Int, parentID: Int?, authorName: String, authorURL: URL?, date: Date?,
                status: WPCommentStatus, contentHTML: String, plainText: String, link: URL?, postTitle: String?) {
        self.id = id
        self.postID = postID
        self.parentID = parentID
        self.authorName = authorName
        self.authorURL = authorURL
        self.date = date
        self.status = status
        self.contentHTML = contentHTML
        self.plainText = plainText
        self.link = link
        self.postTitle = postTitle
    }

    /// Fehlende Rechte (z. B. Rolle „Autor“ darf nicht moderieren) oder abgelaufene Zugangsdaten.
    public static func isPermissionError(_ error: any Error) -> Bool {
        guard let error = error as? KopfstimmeError else { return false }
        switch error {
        case .http(let status, _): return status == 401 || status == 403
        case .wordpress(let code, _):
            return code.hasPrefix("rest_forbidden") || code == "rest_cannot_edit" || code == "rest_cannot_read"
                || code == "rest_comment_invalid_status" || code == "rest_cannot_delete"
                || code == "incorrect_password" || code == "rest_not_logged_in"
        default: return false
        }
    }
}

/// Eine Seite Kommentare samt Gesamtzahlen aus den Headern.
public struct WPCommentPage: Sendable, Equatable {
    public var comments: [WPComment]
    public var total: Int
    public var totalPages: Int

    public init(comments: [WPComment], total: Int, totalPages: Int) {
        self.comments = comments
        self.total = total
        self.totalPages = totalPages
    }
}

// MARK: - API-Form

struct WPAPIComment: Decodable {
    let id: Int
    let post: Int?
    let parent: Int?
    let authorName: String?
    let authorURL: String?
    let dateGMT: String?
    let status: String?
    let link: String?
    let content: WPRenderedField?

    enum CodingKeys: String, CodingKey {
        case id, post, parent, status, link, content
        case authorName = "author_name"
        case authorURL = "author_url"
        case dateGMT = "date_gmt"
    }

    var comment: WPComment {
        let html = content?.rendered ?? content?.raw ?? ""
        let name = HTMLText.decodeEntities(authorName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let url = authorURL.flatMap { $0.isEmpty ? nil : URL(string: $0) }
        return WPComment(
            id: id,
            postID: post ?? 0,
            parentID: (parent ?? 0) > 0 ? parent : nil,
            authorName: name.isEmpty ? "Anonym" : name,
            authorURL: url,
            date: dateGMT.flatMap(WPDate.parse),
            status: WPCommentStatus(api: status),
            contentHTML: html,
            plainText: Gutenberg.plainText(fromHTML: html),
            link: link.flatMap(URL.init(string:)),
            postTitle: nil
        )
    }
}

/// Prüfungen für eine Antwort, bevor sie öffentlich unter einem Kommentar erscheint.
public enum CommentReplySafety {
    /// Alle Links bzw. Web-Adressen im Antworttext (auch „www.beispiel.de“ ohne Schema).
    public static func links(in text: String) -> [String] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let range = NSRange(text.startIndex..., in: text)
        var seen = Set<String>()
        return detector.matches(in: text, range: range).compactMap { match in
            guard let r = Range(match.range, in: text) else { return nil }
            let link = String(text[r])
            return seen.insert(link.lowercased()).inserted ? link : nil
        }
    }

    /// Links, die nicht zur eigenen Website gehören – etwa aus einem Kommentar eingeschleust.
    public static func foreignLinks(in text: String, site: URL) -> [String] {
        links(in: text).filter { link in
            let candidate = link.contains("://") ? link : "https://" + link
            guard let url = URL(string: candidate) else { return true }
            return !WordPressAuth.sameSite(url, site)
        }
    }
}
