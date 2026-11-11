import Foundation

public actor WordPressClient {
    let credentials: WordPressCredentials
    let session: URLSession

    static let postFields = "id,title,content,excerpt,date_gmt,status,link,categories,tags,featured_media"

    public init(credentials: WordPressCredentials, session: URLSession = .shared) {
        self.credentials = credentials
        self.session = session
    }

    // MARK: - Nutzer

    /// GET /wp-json/wp/v2/users/me
    public func currentUserName() async throws -> String {
        struct Me: Decodable { let name: String?; let slug: String? }
        let url = try endpoint("users/me", query: [URLQueryItem(name: "_fields", value: "id,name,slug")])
        let (data, _) = try await perform(try makeRequest(url))
        let me = try decode(Me.self, from: data, what: "Benutzer")
        return HTMLText.decodeEntities(me.name ?? me.slug ?? credentials.username)
    }

    // MARK: - Posts

    public func fetchPosts(page: Int, perPage: Int = 100, status: PostStatus = .publish)
        async throws -> (posts: [WPPost], totalPages: Int) {
        let url = try endpoint("posts", query: [
            URLQueryItem(name: "context", value: "edit"),
            URLQueryItem(name: "per_page", value: String(min(max(perPage, 1), 100))),
            URLQueryItem(name: "page", value: String(max(page, 1))),
            URLQueryItem(name: "status", value: status.rawValue),
            URLQueryItem(name: "_fields", value: Self.postFields),
        ])
        let (data, http) = try await perform(try makeRequest(url))
        let posts = try WPPost.listFromAPI(data)
        return (posts, Self.totalPages(http))
    }

    public func fetchRecentPosts(limit: Int) async throws -> [WPPost] {
        guard limit > 0 else { return [] }
        let perPage = min(limit, 100)
        var result: [WPPost] = []
        var page = 1
        while result.count < limit {
            let batch = try await fetchPosts(page: page, perPage: perPage)
            result.append(contentsOf: batch.posts)
            if batch.posts.isEmpty || page >= batch.totalPages { break }
            page += 1
        }
        return Array(result.prefix(limit))
    }

    public func fetchPost(id: Int) async throws -> WPPost {
        let url = try endpoint("posts/\(id)", query: [
            URLQueryItem(name: "context", value: "edit"),
            URLQueryItem(name: "_fields", value: Self.postFields),
        ])
        let (data, _) = try await perform(try makeRequest(url))
        return try WPPost.fromAPI(data)
    }

    public func createPost(_ payload: PostPayload) async throws -> WPPost {
        let url = try endpoint("posts")
        let (data, _) = try await perform(try makeRequest(url, method: "POST", json: try payload.requestBody()))
        return try WPPost.fromAPI(data)
    }

    public func updatePost(id: Int, _ payload: PostPayload) async throws -> WPPost {
        let url = try endpoint("posts/\(id)")
        let (data, _) = try await perform(try makeRequest(url, method: "POST", json: try payload.requestBody()))
        return try WPPost.fromAPI(data)
    }

    // MARK: - Kategorien & Schlagwörter

    public func categories() async throws -> [WPTerm] {
        try await fetchTerms(taxonomy: "categories", search: nil)
    }

    public func tags(search: String? = nil) async throws -> [WPTerm] {
        try await fetchTerms(taxonomy: "tags", search: search)
    }

    /// legt fehlende an
    public func ensureCategoryIDs(names: [String]) async throws -> [Int] {
        let wanted = Self.cleanNames(names)
        guard !wanted.isEmpty else { return [] }
        let existing = try await categories()
        var ids: [Int] = []
        for name in wanted {
            let id: Int
            if let match = existing.first(where: { Self.sameName($0.name, name) }) {
                id = match.id
            } else {
                id = try await createTerm(taxonomy: "categories", name: name)
            }
            if !ids.contains(id) { ids.append(id) }
        }
        return ids
    }

    public func ensureTagIDs(names: [String]) async throws -> [Int] {
        let wanted = Self.cleanNames(names)
        var ids: [Int] = []
        for name in wanted {
            let found = try await tags(search: name)
            let id: Int
            if let match = found.first(where: { Self.sameName($0.name, name) }) {
                id = match.id
            } else {
                id = try await createTerm(taxonomy: "tags", name: name)
            }
            if !ids.contains(id) { ids.append(id) }
        }
        return ids
    }

    // MARK: - Medien

    public func uploadMedia(data: Data, filename: String, mimeType: String,
                            altText: String?, caption: String?) async throws -> WPMedia {
        let url = try endpoint("media")
        var request = try makeRequest(url, method: "POST")
        request.setValue(mimeType, forHTTPHeaderField: "Content-Type")
        request.setValue("attachment; filename=\"\(Self.safeFilename(filename))\"",
                         forHTTPHeaderField: "Content-Disposition")
        request.httpBody = data
        request.timeoutInterval = 300
        let (body, _) = try await perform(request)
        let media = try decode(WPMedia.self, from: body, what: "Medium")

        var fields: [String: String] = [:]
        if let altText, !altText.isEmpty { fields["alt_text"] = altText }
        if let caption, !caption.isEmpty { fields["caption"] = caption }
        guard !fields.isEmpty else { return media }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let updateURL = try endpoint("media/\(media.id)")
        let (updated, _) = try await perform(try makeRequest(updateURL, method: "POST", json: try encoder.encode(fields)))
        return (try? JSONDecoder().decode(WPMedia.self, from: updated)) ?? media
    }

    // MARK: - URLs

    /// /wp-admin/post.php?post=ID&action=edit
    public nonisolated func editorURL(postID: Int) -> URL {
        URL(string: WordPressAuth.siteBase(credentials.siteURL) + "/wp-admin/post.php?post=\(postID)&action=edit")
            ?? credentials.siteURL
    }

    /// /?p=ID&preview=true
    public nonisolated func previewURL(postID: Int) -> URL {
        URL(string: WordPressAuth.siteBase(credentials.siteURL) + "/?p=\(postID)&preview=true")
            ?? credentials.siteURL
    }

    // MARK: - Intern

    nonisolated func endpoint(_ path: String, query: [URLQueryItem] = []) throws -> URL {
        let text = WordPressAuth.siteBase(credentials.siteURL) + "/wp-json/wp/v2/" + path
        guard var components = URLComponents(string: text) else { throw KopfstimmeError.invalidURL(text) }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw KopfstimmeError.invalidURL(text) }
        return url
    }

    nonisolated func makeRequest(_ url: URL, method: String = "GET", json: Data? = nil) throws -> URLRequest {
        let user = credentials.username.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = credentials.appPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty, !password.isEmpty else { throw KopfstimmeError.missingCredentials }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 60
        let token = Data("\(user):\(password)".utf8).base64EncodedString()
        request.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let json {
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = json
        }
        return request
    }

    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, http) = try await HTTP.perform(request, session: session)
        guard (200..<300).contains(http.statusCode) else {
            throw Self.apiError(data: data, status: http.statusCode)
        }
        return (data, http)
    }

    func decode<T: Decodable>(_ type: T.Type, from data: Data, what: String) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw KopfstimmeError.decoding("\(what): \(error.localizedDescription)")
        }
    }

    func fetchTerms(taxonomy: String, search: String?) async throws -> [WPTerm] {
        var terms: [WPTerm] = []
        var page = 1
        while page <= 20 {
            var query = [
                URLQueryItem(name: "per_page", value: "100"),
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "_fields", value: "id,name,slug"),
            ]
            if let search, !search.isEmpty {
                query.append(URLQueryItem(name: "search", value: search))
            }
            let (data, http) = try await perform(try makeRequest(try endpoint(taxonomy, query: query)))
            let batch = try decode([WPAPITerm].self, from: data, what: "Begriffe").map(\.term)
            terms.append(contentsOf: batch)
            if batch.isEmpty || page >= Self.totalPages(http) { break }
            page += 1
        }
        return terms
    }

    /// POST /categories bzw. /tags {name}; bei term_exists wird die vorhandene ID genommen.
    func createTerm(taxonomy: String, name: String) async throws -> Int {
        let body = try JSONEncoder().encode(["name": name])
        let request = try makeRequest(try endpoint(taxonomy), method: "POST", json: body)
        let (data, http) = try await HTTP.perform(request, session: session)
        if (200..<300).contains(http.statusCode) {
            return try decode(WPAPITerm.self, from: data, what: "Begriff").id
        }
        if let error = try? JSONDecoder().decode(WPAPIError.self, from: data),
           error.code == "term_exists", let existing = error.data?.termId {
            return existing
        }
        throw Self.apiError(data: data, status: http.statusCode)
    }

    static func apiError(data: Data, status: Int) -> KopfstimmeError {
        if let error = try? JSONDecoder().decode(WPAPIError.self, from: data) {
            return .wordpress(code: error.code, message: HTMLText.decodeEntities(error.message))
        }
        return .http(status: status, message: HTTP.bodySnippet(data))
    }

    static func totalPages(_ response: HTTPURLResponse) -> Int {
        let header = response.value(forHTTPHeaderField: "X-WP-TotalPages") ?? ""
        return max(Int(header.trimmingCharacters(in: .whitespaces)) ?? 1, 1)
    }

    static func cleanNames(_ names: [String]) -> [String] {
        var result: [String] = []
        for raw in names {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !result.contains(where: { sameName($0, name) }) else { continue }
            result.append(name)
        }
        return result
    }

    static func sameName(_ lhs: String, _ rhs: String) -> Bool {
        lhs.trimmingCharacters(in: .whitespacesAndNewlines)
            .compare(rhs.trimmingCharacters(in: .whitespacesAndNewlines),
                     options: [.caseInsensitive]) == .orderedSame
    }

    /// ASCII-sicherer Dateiname für Content-Disposition.
    static func safeFilename(_ filename: String) -> String {
        let folded = filename.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "de_DE"))
            .replacingOccurrences(of: "ß", with: "ss")
        var result = ""
        for scalar in folded.unicodeScalars {
            if scalar.isASCII, CharacterSet.alphanumerics.contains(scalar) || scalar == "." || scalar == "-" || scalar == "_" {
                result.unicodeScalars.append(scalar)
            } else {
                result += "-"
            }
        }
        while result.contains("--") { result = result.replacingOccurrences(of: "--", with: "-") }
        result = result.trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        return result.isEmpty ? "bild.jpg" : result
    }
}
