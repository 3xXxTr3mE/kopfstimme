import Foundation
import Testing
@testable import KopfstimmeKit

@Suite("Core WordPress")
struct CoreWordPressTests {
    static let postJSON = """
    {
      "id": 4711,
      "date_gmt": "2026-10-01T08:00:00",
      "status": "publish",
      "link": "https://kopfnotiz.de/2026/10/01/mein-post/",
      "title": {"raw": "", "rendered": "Apple &amp; ich &#8211; &#8220;Liebe&#8221;"},
      "content": {"raw": "<!-- wp:paragraph -->\\n<p>Hallo <strong>Welt</strong> &amp; Co.</p>\\n<!-- /wp:paragraph -->", "rendered": "<p>Hallo</p>", "protected": false, "block_version": 1},
      "excerpt": {"raw": "", "rendered": "<p>Hallo Welt &hellip;</p>\\n", "protected": false},
      "featured_media": 0,
      "categories": [3, 5],
      "tags": [12]
    }
    """

    static func makeClient(host: String) -> WordPressClient {
        WordPressClient(
            credentials: WordPressCredentials(siteURL: URL(string: "https://\(host)")!,
                                              username: "patrick", appPassword: "abcd efgh ijkl"),
            session: CoreTestSupport.session())
    }

    // MARK: Dekodierung

    @Test func decodesEditContextPost() throws {
        let post = try WPPost.fromAPI(Data(Self.postJSON.utf8))
        #expect(post.id == 4711)
        #expect(post.title == "Apple & ich – “Liebe”")
        #expect(post.contentRaw.hasPrefix("<!-- wp:paragraph -->"))
        #expect(post.excerpt == "Hallo Welt …")
        #expect(post.date == Date(timeIntervalSince1970: 1_790_841_600))
        #expect(post.status == .publish)
        #expect(post.link?.absoluteString == "https://kopfnotiz.de/2026/10/01/mein-post/")
        #expect(post.categories == [3, 5])
        #expect(post.tags == [12])
        #expect(post.featuredMedia == nil)
        #expect(post.plainText == "Hallo Welt & Co.")
    }

    @Test func prefersRawTitleAndExcerpt() throws {
        let json = """
        {"id":1,"title":{"raw":"Roh &amp; echt","rendered":"Gerendert"},"content":{"rendered":"<p>Nur gerendert</p>"},
         "excerpt":{"raw":"Eigener Auszug","rendered":"<p>x</p>"},"status":"draft","featured_media":9}
        """
        let post = try WPPost.fromAPI(Data(json.utf8))
        #expect(post.title == "Roh & echt")
        #expect(post.contentRaw == "<p>Nur gerendert</p>")
        #expect(post.excerpt == "Eigener Auszug")
        #expect(post.status == .draft)
        #expect(post.featuredMedia == 9)
        #expect(post.date == nil)
    }

    @Test func wpDateRoundTrip() throws {
        let date = try #require(WPDate.parse("2026-12-24T18:30:05"))
        #expect(date == Date(timeIntervalSince1970: 1_798_137_005))
        #expect(WPDate.format(date) == "2026-12-24T18:30:05")
        #expect(WPDate.parse("kaputt") == nil)
    }

    @Test func wpPostIsCodableForStorage() throws {
        let post = try WPPost.fromAPI(Data(Self.postJSON.utf8))
        let data = try JSONEncoder().encode(post)
        #expect(try JSONDecoder().decode(WPPost.self, from: data) == post)
    }

    // MARK: Payload

    @Test func payloadBodyOmitsNilFields() throws {
        let payload = PostPayload(title: "Titel", content: "<!-- wp:paragraph -->\n<p>x</p>\n<!-- /wp:paragraph -->")
        let json = try CoreTestSupport.json(try payload.requestBody())
        #expect(Set(json.keys) == ["title", "content", "status"])
        #expect(json["status"] as? String == "draft")
    }

    @Test func payloadBodyFull() throws {
        let payload = PostPayload(title: "T", content: "C", excerpt: "E", status: .future,
                                  date: Date(timeIntervalSince1970: 1_798_137_005), slug: "mein-slug",
                                  categories: [1, 2], tags: [3], featuredMedia: 44,
                                  meta: ["_yoast_wpseo_metadesc": "Beschreibung"])
        let json = try CoreTestSupport.json(try payload.requestBody())
        #expect(json["status"] as? String == "future")
        #expect(json["date_gmt"] as? String == "2026-12-24T18:30:05")
        #expect(json["slug"] as? String == "mein-slug")
        #expect(json["excerpt"] as? String == "E")
        #expect(json["categories"] as? [Int] == [1, 2])
        #expect(json["tags"] as? [Int] == [3])
        #expect(json["featured_media"] as? Int == 44)
        #expect((json["meta"] as? [String: String])?["_yoast_wpseo_metadesc"] == "Beschreibung")
    }

    // MARK: Auth

    @Test func authorizationURL() throws {
        let id = try #require(UUID(uuidString: "12345678-1234-1234-1234-1234567890AB"))
        let url = WordPressAuth.authorizationURL(site: URL(string: "https://kopfnotiz.de/")!, appID: id)
        #expect(url.absoluteString ==
            "https://kopfnotiz.de/wp-admin/authorize-application.php?app_name=Kopfstimme&app_id=12345678-1234-1234-1234-1234567890ab&success_url=kopfstimme%3A%2F%2Fwp-auth")
    }

    @Test func callbackParsing() throws {
        let url = try #require(URL(string: "kopfstimme://wp-auth?site_url=https%3A%2F%2Fkopfnotiz.de&user_login=patrick&password=abcd%20efgh%20ijkl"))
        let credentials = try #require(WordPressAuth.credentials(fromCallback: url))
        #expect(credentials.siteURL.absoluteString == "https://kopfnotiz.de")
        #expect(credentials.username == "patrick")
        #expect(credentials.appPassword == "abcd efgh ijkl")

        let plus = try #require(URL(string: "kopfstimme://wp-auth?site_url=https://kopfnotiz.de/&user_login=p&password=ab+cd"))
        #expect(WordPressAuth.credentials(fromCallback: plus)?.appPassword == "ab cd")

        let rejected = try #require(URL(string: "kopfstimme://wp-auth?success=false"))
        #expect(WordPressAuth.credentials(fromCallback: rejected) == nil)

        let incomplete = try #require(URL(string: "kopfstimme://wp-auth?site_url=https%3A%2F%2Fkopfnotiz.de&user_login=patrick"))
        #expect(WordPressAuth.credentials(fromCallback: incomplete) == nil)
    }

    @Test func normalizesSiteURL() {
        #expect(WordPressAuth.normalizeSiteURL("kopfnotiz.de")?.absoluteString == "https://kopfnotiz.de")
        #expect(WordPressAuth.normalizeSiteURL("  https://Kopfnotiz.de/  ")?.absoluteString == "https://kopfnotiz.de")
        #expect(WordPressAuth.normalizeSiteURL("http://example.com/blog/")?.absoluteString == "http://example.com/blog")
        #expect(WordPressAuth.normalizeSiteURL("") == nil)
        #expect(WordPressAuth.normalizeSiteURL("   ") == nil)
        #expect(WordPressAuth.normalizeSiteURL("kopf notiz.de") == nil)
        #expect(WordPressAuth.normalizeSiteURL("ftp://kopfnotiz.de") == nil)
        #expect(WordPressAuth.normalizeSiteURL("kopfnotiz") == nil)
    }

    @Test func editorAndPreviewURLs() {
        let client = Self.makeClient(host: "kopfnotiz.de")
        #expect(client.editorURL(postID: 42).absoluteString == "https://kopfnotiz.de/wp-admin/post.php?post=42&action=edit")
        #expect(client.previewURL(postID: 42).absoluteString == "https://kopfnotiz.de/?p=42&preview=true")
    }

    @Test func safeFilename() {
        #expect(WordPressClient.safeFilename("Größe Bild 1.jpg") == "Grosse-Bild-1.jpg")
        #expect(WordPressClient.safeFilename("\"\"") == "bild.jpg")
    }

    // MARK: Netzwerk (Mock)

    @Test func fetchPostsSendsQueryAndAuth() async throws {
        let host = CoreTestSupport.uniqueHost("wp")
        let log = CoreRequestLog()
        let body = "[" + Self.postJSON + "]"
        CoreMockURLProtocol.register(host: host) { request, data in
            log.append(request, data)
            return CoreMockURLProtocol.Reply(headers: ["Content-Type": "application/json", "X-WP-TotalPages": "3"],
                                             body: Data(body.utf8))
        }
        let client = Self.makeClient(host: host)
        let result = try await client.fetchPosts(page: 2, perPage: 10)
        #expect(result.posts.count == 1)
        #expect(result.totalPages == 3)

        let request = try #require(log.entries.first?.request)
        #expect(request.url?.path == "/wp-json/wp/v2/posts")
        let query = CoreTestSupport.query(request.url)
        #expect(query["context"] == "edit")
        #expect(query["per_page"] == "10")
        #expect(query["page"] == "2")
        #expect(query["status"] == "publish")
        #expect(query["_fields"] == "id,title,content,excerpt,date_gmt,status,link,categories,tags,featured_media")
        let expectedAuth = "Basic " + Data("patrick:abcd efgh ijkl".utf8).base64EncodedString()
        #expect(request.value(forHTTPHeaderField: "Authorization") == expectedAuth)
    }

    @Test func fetchPostStatusesChunksAndDeduplicates() async throws {
        let host = CoreTestSupport.uniqueHost("wp")
        let log = CoreRequestLog()
        CoreMockURLProtocol.register(host: host) { request, data in
            log.append(request, data)
            let ids = (CoreTestSupport.query(request.url)["include"] ?? "").split(separator: ",")
            let items = ids.prefix(2).map { #"{"id":\#($0),"title":{"raw":"P"},"status":"publish","date_gmt":"2026-11-30T09:00:00"}"# }
            return CoreMockURLProtocol.Reply(body: Data(("[" + items.joined(separator: ",") + "]").utf8))
        }
        let ids = Array(1...150) + [3, 0, -4]
        let posts = try await Self.makeClient(host: host).fetchPostStatuses(ids: ids)
        #expect(posts.map(\.id) == [1, 2, 101, 102])
        #expect(posts.allSatisfy { $0.status == .publish && $0.contentRaw.isEmpty })

        #expect(log.entries.count == 2)
        let first = CoreTestSupport.query(try #require(log.entries.first?.request.url))
        #expect(first["include"]?.split(separator: ",").count == 100)
        #expect(first["per_page"] == "100")
        #expect(first["status"] == "draft,pending,future,publish,private")
        #expect(first["context"] == "edit")
        #expect(first["_fields"] == "id,title,date_gmt,status,link")
        let second = CoreTestSupport.query(try #require(log.entries.last?.request.url))
        #expect(second["include"]?.split(separator: ",").count == 50)
        #expect(second["per_page"] == "50")
    }

    @Test func fetchPostStatusesSkipsRequestWithoutIDs() async throws {
        let host = CoreTestSupport.uniqueHost("wp")
        let log = CoreRequestLog()
        CoreMockURLProtocol.register(host: host) { request, data in
            log.append(request, data)
            return CoreMockURLProtocol.Reply(body: Data("[]".utf8))
        }
        let posts = try await Self.makeClient(host: host).fetchPostStatuses(ids: [])
        #expect(posts.isEmpty)
        #expect(log.entries.isEmpty)
    }

    @Test func fetchRecentPostsPaginates() async throws {
        let host = CoreTestSupport.uniqueHost("wp")
        CoreMockURLProtocol.register(host: host) { request, _ in
            let page = Int(CoreTestSupport.query(request.url)["page"] ?? "1") ?? 1
            let items = (0..<2).map { index in
                #"{"id":\#(page * 10 + index),"title":{"raw":"P"},"content":{"raw":""},"status":"publish"}"#
            }
            return CoreMockURLProtocol.Reply(headers: ["X-WP-TotalPages": "5"],
                                             body: Data(("[" + items.joined(separator: ",") + "]").utf8))
        }
        let posts = try await Self.makeClient(host: host).fetchRecentPosts(limit: 5)
        #expect(posts.map(\.id) == [10, 11, 20, 21, 30])
    }

    @Test func createPostPostsJSON() async throws {
        let host = CoreTestSupport.uniqueHost("wp")
        let log = CoreRequestLog()
        let reply = Self.postJSON.replacingOccurrences(of: "\"publish\"", with: "\"draft\"")
        CoreMockURLProtocol.register(host: host) { request, data in
            log.append(request, data)
            return CoreMockURLProtocol.Reply(status: 201, body: Data(reply.utf8))
        }
        let post = try await Self.makeClient(host: host)
            .createPost(PostPayload(title: "Neu", content: "<p>x</p>", tags: [7]))
        #expect(post.status == .draft)
        let entry = try #require(log.entries.first)
        #expect(entry.request.httpMethod == "POST")
        #expect(entry.request.url?.path == "/wp-json/wp/v2/posts")
        let json = try CoreTestSupport.json(entry.body)
        #expect(json["title"] as? String == "Neu")
        #expect(json["status"] as? String == "draft")
        #expect(json["tags"] as? [Int] == [7])
    }

    @Test func updatePostUsesID() async throws {
        let host = CoreTestSupport.uniqueHost("wp")
        let log = CoreRequestLog()
        CoreMockURLProtocol.register(host: host) { request, data in
            log.append(request, data)
            return CoreMockURLProtocol.Reply(body: Data(Self.postJSON.utf8))
        }
        _ = try await Self.makeClient(host: host).updatePost(id: 4711, PostPayload(title: "A", content: "B"))
        #expect(log.entries.first?.request.url?.path == "/wp-json/wp/v2/posts/4711")
        #expect(log.entries.first?.request.httpMethod == "POST")
    }

    @Test func ensureCategoryIDsCreatesMissingAndHandlesTermExists() async throws {
        let host = CoreTestSupport.uniqueHost("wp")
        let log = CoreRequestLog()
        CoreMockURLProtocol.register(host: host) { request, data in
            log.append(request, data)
            if request.httpMethod == "GET" {
                return CoreMockURLProtocol.Reply(headers: ["X-WP-TotalPages": "1"], body: Data(
                    #"[{"id":3,"name":"Apple &amp; Mac","slug":"apple-mac"},{"id":5,"name":"Smart Home","slug":"smart-home"}]"#.utf8))
            }
            let name = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["name"] as? String
            if name == "Fotografie" {
                return CoreMockURLProtocol.Reply(status: 201, body: Data(#"{"id":9,"name":"Fotografie","slug":"fotografie"}"#.utf8))
            }
            return CoreMockURLProtocol.Reply(status: 400, body: Data(
                #"{"code":"term_exists","message":"A term with the name provided already exists.","data":{"status":400,"term_id":77}}"#.utf8))
        }
        let ids = try await Self.makeClient(host: host)
            .ensureCategoryIDs(names: ["apple & mac", "Fotografie", "Podcast", " fotografie "])
        #expect(ids == [3, 9, 77])
        let posts = log.entries.filter { $0.request.httpMethod == "POST" }
        #expect(posts.count == 2)
    }

    @Test func ensureTagIDsSearchesThenCreates() async throws {
        let host = CoreTestSupport.uniqueHost("wp")
        CoreMockURLProtocol.register(host: host) { request, _ in
            if request.httpMethod == "GET" {
                let search = CoreTestSupport.query(request.url)["search"] ?? ""
                if search == "iPhone" {
                    return CoreMockURLProtocol.Reply(body: Data(
                        #"[{"id":20,"name":"iPhone 17","slug":"iphone-17"},{"id":21,"name":"iPhone","slug":"iphone"}]"#.utf8))
                }
                return CoreMockURLProtocol.Reply(body: Data("[]".utf8))
            }
            return CoreMockURLProtocol.Reply(status: 201, body: Data(#"{"id":99,"name":"Neu","slug":"neu"}"#.utf8))
        }
        let ids = try await Self.makeClient(host: host).ensureTagIDs(names: ["iPhone", "Neu"])
        #expect(ids == [21, 99])
    }

    @Test func uploadMediaSendsRawBodyAndUpdatesAlt() async throws {
        let host = CoreTestSupport.uniqueHost("wp")
        let log = CoreRequestLog()
        CoreMockURLProtocol.register(host: host) { request, data in
            log.append(request, data)
            if request.url?.path == "/wp-json/wp/v2/media" {
                return CoreMockURLProtocol.Reply(status: 201, body: Data(
                    #"{"id":123,"source_url":"https://kopfnotiz.de/wp-content/uploads/2026/11/bild.jpg","alt_text":""}"#.utf8))
            }
            return CoreMockURLProtocol.Reply(body: Data(
                #"{"id":123,"source_url":"https://kopfnotiz.de/wp-content/uploads/2026/11/bild.jpg","alt_text":"Alt"}"#.utf8))
        }
        let image = Data([0xFF, 0xD8, 0xFF, 0xE0])
        let media = try await Self.makeClient(host: host)
            .uploadMedia(data: image, filename: "bild.jpg", mimeType: "image/jpeg", altText: "Alt", caption: "Unterschrift")
        #expect(media == WPMedia(id: 123, sourceURL: URL(string: "https://kopfnotiz.de/wp-content/uploads/2026/11/bild.jpg")!))

        let entries = log.entries
        #expect(entries.count == 2)
        #expect(entries[0].request.value(forHTTPHeaderField: "Content-Type") == "image/jpeg")
        #expect(entries[0].request.value(forHTTPHeaderField: "Content-Disposition") == "attachment; filename=\"bild.jpg\"")
        #expect(entries[0].body == image)
        #expect(entries[1].request.url?.path == "/wp-json/wp/v2/media/123")
        let json = try CoreTestSupport.json(entries[1].body)
        #expect(json["alt_text"] as? String == "Alt")
        #expect(json["caption"] as? String == "Unterschrift")
    }

    @Test func mapsWordPressErrors() async throws {
        let host = CoreTestSupport.uniqueHost("wp")
        CoreMockURLProtocol.register(host: host) { _, _ in
            CoreMockURLProtocol.Reply(status: 401, body: Data(
                #"{"code":"incorrect_password","message":"Das angegebene Passwort ist kein g&uuml;ltiges Anwendungspasswort.","data":{"status":401}}"#.utf8))
        }
        await #expect(throws: KopfstimmeError.wordpress(code: "incorrect_password",
                                                         message: "Das angegebene Passwort ist kein gültiges Anwendungspasswort.")) {
            _ = try await Self.makeClient(host: host).currentUserName()
        }
    }

    @Test func currentUserName() async throws {
        let host = CoreTestSupport.uniqueHost("wp")
        let log = CoreRequestLog()
        CoreMockURLProtocol.register(host: host) { request, data in
            log.append(request, data)
            return CoreMockURLProtocol.Reply(body: Data(#"{"id":1,"name":"Patrick &amp; Co","slug":"patrick"}"#.utf8))
        }
        #expect(try await Self.makeClient(host: host).currentUserName() == "Patrick & Co")
        #expect(log.entries.first?.request.url?.path == "/wp-json/wp/v2/users/me")
    }

    @Test func missingCredentialsThrow() async {
        let client = WordPressClient(credentials: WordPressCredentials(siteURL: URL(string: "https://x.de")!,
                                                                       username: "", appPassword: ""),
                                     session: CoreTestSupport.session())
        await #expect(throws: KopfstimmeError.missingCredentials) {
            _ = try await client.categories()
        }
    }

    @Test func callbackValidation() throws {
        let requested = URL(string: "https://kopfnotiz.de")!
        // falscher Host
        let wrongHost = try #require(URL(string: "kopfstimme://evil?site_url=https%3A%2F%2Fkopfnotiz.de&user_login=p&password=x"))
        #expect(WordPressAuth.credentials(fromCallback: wrongHost) == nil)
        #expect(throws: KopfstimmeError.self) { _ = try WordPressAuth.credentials(fromCallback: wrongHost, requestedSite: requested) }
        // www.-Unterschied ist ok
        let www = try #require(URL(string: "kopfstimme://wp-auth?site_url=https%3A%2F%2Fwww.kopfnotiz.de&user_login=p&password=x"))
        let creds = try #require(try WordPressAuth.credentials(fromCallback: www, requestedSite: requested))
        #expect(creds.siteURL.host() == "www.kopfnotiz.de")
        // anderer Blog
        let other = try #require(URL(string: "kopfstimme://wp-auth?site_url=https%3A%2F%2Fevil.example&user_login=p&password=x"))
        #expect(throws: KopfstimmeError.siteMismatch(expected: "kopfnotiz.de", actual: "evil.example")) {
            _ = try WordPressAuth.credentials(fromCallback: other, requestedSite: requested)
        }
        // http abgelehnt
        let http = try #require(URL(string: "kopfstimme://wp-auth?site_url=http%3A%2F%2Fkopfnotiz.de&user_login=p&password=x"))
        #expect(WordPressAuth.credentials(fromCallback: http) == nil)
        #expect(throws: KopfstimmeError.insecureSite("kopfnotiz.de")) {
            _ = try WordPressAuth.credentials(fromCallback: http, requestedSite: requested)
        }
        // abgelehnt im Browser
        let rejected = try #require(URL(string: "kopfstimme://wp-auth?success=false"))
        #expect(try WordPressAuth.credentials(fromCallback: rejected, requestedSite: requested) == nil)
        #expect(throws: KopfstimmeError.insecureSite("kopfnotiz.de")) { _ = try WordPressAuth.validatedSiteURL("http://kopfnotiz.de") }
        #expect(try WordPressAuth.validatedSiteURL("kopfnotiz.de").absoluteString == "https://kopfnotiz.de")
    }

    @Test func uploadMediaSurvivesFailingDetailsUpdate() async throws {
        let host = CoreTestSupport.uniqueHost("wp")
        CoreMockURLProtocol.register(host: host) { request, _ in
            if request.url?.path.hasSuffix("/media") == true {
                return CoreMockURLProtocol.Reply(status: 201, body: Data(#"{"id":7,"source_url":"https://\#(host)/a.jpg"}"#.utf8))
            }
            return CoreMockURLProtocol.Reply(status: 500, body: Data("kaputt".utf8))
        }
        let media = try await Self.makeClient(host: host).uploadMedia(data: Data([1]), filename: "a.jpg", mimeType: "image/jpeg",
                                                                      altText: "Alt", caption: nil)
        #expect(media.id == 7)
    }

    @Test func siteInfoAndFindPosts() async throws {
        let host = CoreTestSupport.uniqueHost("wp")
        CoreMockURLProtocol.register(host: host) { request, _ in
            let path = request.url?.path ?? ""
            if path == "/wp-json" || path == "/wp-json/" {
                return CoreMockURLProtocol.Reply(body: Data(#"{"name":"Kopf &amp; Notiz","description":"Untertitel"}"#.utf8))
            }
            let query = request.url?.query ?? ""
            #expect(query.contains("slug=mein-post"))
            #expect(query.contains("status=draft"))
            return CoreMockURLProtocol.Reply(body: Data(#"[{"id":5,"title":{"raw":"T"},"status":"draft"}]"#.utf8))
        }
        let client = Self.makeClient(host: host)
        #expect(try await client.siteInfo() == WPSiteInfo(name: "Kopf & Notiz", description: "Untertitel"))
        #expect(try await client.findPosts(slug: "mein-post").map(\.id) == [5])
    }
}
