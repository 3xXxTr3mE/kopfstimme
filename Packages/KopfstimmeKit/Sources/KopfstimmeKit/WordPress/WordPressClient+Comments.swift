import Foundation

/// Kommentare lesen, beantworten und moderieren (WordPress-REST `/wp/v2/comments`).
///
/// Moderieren (Status ändern, Papierkorb) und `status=hold` lesen braucht die Berechtigung `moderate_comments`
/// bzw. `edit_posts` – mit der Rolle „Autor“ antwortet WordPress mit 401/403 (`WPComment.isPermissionError`).
extension WordPressClient {
    static let commentFields = "id,post,parent,author_name,author_url,date_gmt,status,link,content"

    /// GET /comments?status=…&context=edit – neueste zuerst, Post-Titel ergänzt.
    public func fetchComments(filter: WPCommentFilter, page: Int = 1, perPage: Int = 30) async throws -> WPCommentPage {
        let url = try endpoint("comments", query: [
            URLQueryItem(name: "context", value: "edit"),
            URLQueryItem(name: "status", value: filter.statusQuery),
            URLQueryItem(name: "per_page", value: String(min(max(perPage, 1), 100))),
            URLQueryItem(name: "page", value: String(max(page, 1))),
            URLQueryItem(name: "orderby", value: "date_gmt"),
            URLQueryItem(name: "order", value: "desc"),
            URLQueryItem(name: "_fields", value: Self.commentFields),
        ])
        let (data, http) = try await perform(try makeRequest(url))
        var comments = try decode([WPAPIComment].self, from: data, what: "Kommentare").map(\.comment)
        let total = Int(http.value(forHTTPHeaderField: "X-WP-Total")?.trimmingCharacters(in: .whitespaces) ?? "")
            ?? comments.count
        let titles = await postTitles(for: comments.map(\.postID))
        for index in comments.indices {
            comments[index].postTitle = titles[comments[index].postID]
        }
        return WPCommentPage(comments: comments, total: total, totalPages: Self.totalPages(http))
    }

    /// Anzahl wartender Kommentare (eine schlanke Abfrage, Zahl aus `X-WP-Total`).
    public func pendingCommentCount() async throws -> Int {
        let url = try endpoint("comments", query: [
            URLQueryItem(name: "context", value: "edit"),
            URLQueryItem(name: "status", value: WPCommentFilter.pending.statusQuery),
            URLQueryItem(name: "per_page", value: "1"),
            URLQueryItem(name: "_fields", value: "id"),
        ])
        let (_, http) = try await perform(try makeRequest(url))
        return Int(http.value(forHTTPHeaderField: "X-WP-Total")?.trimmingCharacters(in: .whitespaces) ?? "") ?? 0
    }

    /// Öffentliche Antwort auf einen Kommentar: POST /comments {post, parent, content}. Den Status bestimmt
    /// WordPress (wer moderieren darf, wird direkt freigegeben). Klartext wird HTML-maskiert.
    public func reply(to comment: WPComment, text: String) async throws -> WPComment {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw KopfstimmeError.wordpress(code: "empty_reply", message: "Die Antwort ist leer.")
        }
        struct Body: Encodable { let post: Int; let parent: Int; let content: String }
        let body = try JSONEncoder().encode(Body(post: comment.postID, parent: comment.id,
                                                 content: HTMLText.escapeText(trimmed)))
        let (data, _) = try await perform(try makeRequest(try endpoint("comments"), method: "POST", json: body))
        return try decode(WPAPIComment.self, from: data, what: "Kommentar").comment
    }

    /// Freigeben, zurückhalten oder als Spam markieren: POST /comments/{id} {status}.
    public func setCommentStatus(id: Int, to status: WPCommentStatus) async throws -> WPComment {
        guard let value = status.requestValue else {
            throw KopfstimmeError.wordpress(code: "invalid_status", message: "Diesen Status kann man nicht setzen.")
        }
        let body = try JSONEncoder().encode(["status": value])
        let (data, _) = try await perform(try makeRequest(try endpoint("comments/\(id)"), method: "POST", json: body))
        return try decode(WPAPIComment.self, from: data, what: "Kommentar").comment
    }

    /// In den Papierkorb (DELETE ohne `force` – lässt sich in WordPress wiederherstellen).
    public func trashComment(id: Int) async throws {
        _ = try await perform(try makeRequest(try endpoint("comments/\(id)"), method: "DELETE"))
    }

    /// Titel zu Post-IDs; Fehler sind hier egal (die Liste kommt auch ohne Titel aus).
    func postTitles(for ids: [Int]) async -> [Int: String] {
        let unique = Array(Set(ids.filter { $0 > 0 })).sorted()
        guard !unique.isEmpty, let posts = try? await fetchPostStatuses(ids: unique) else { return [:] }
        var result: [Int: String] = [:]
        for post in posts where !post.title.isEmpty { result[post.id] = post.title }
        return result
    }
}
