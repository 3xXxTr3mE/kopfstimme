import Foundation
import Observation
import KopfstimmeKit

/// Kommentar-Inbox: lädt Kommentare aus WordPress, beantwortet und moderiert sie.
/// Öffentlich wirksame Aktionen (antworten, freigeben, Spam, Papierkorb) laufen nur auf ausdrücklichen Tipp.
@Observable @MainActor
final class CommentInbox {
    static let shared = CommentInbox()

    var filter: WPCommentFilter = .pending
    private(set) var comments: [WPComment] = []
    /// Ausstehende Kommentare (für die Plakette), `nil` = unbekannt.
    private(set) var pendingCount: Int?
    private(set) var isLoading = false
    private(set) var hasMore = false
    /// Lesbarer Fehler der letzten Abfrage.
    private(set) var errorMessage: String?
    /// Der letzte Fehler war ein Rechteproblem (z. B. Rolle „Autor“).
    private(set) var lacksPermission = false
    /// Zuletzt erfolgreich geladene Seite.
    @ObservationIgnored private var page = 1
    @ObservationIgnored private var lastCountRefresh: Date?
    /// Jede Abfrage bekommt eine Nummer; nur die jüngste darf Liste, Seite und `isLoading` setzen.
    @ObservationIgnored private var generation = 0
    /// Kommentare, deren Detail gerade offen ist: Sie bleiben in der Liste, auch wenn sie nach einer
    /// Moderation nicht mehr zum Filter passen – sonst springt das Detail weg und ein Antworttext ginge verloren.
    @ObservationIgnored private var viewingIDs: Set<Int> = []

    /// Demo-Modus: Beispielkommentare ohne Netz.
    private var isDemo: Bool { DemoData.isActive }

    // MARK: Laden

    func reload(using app: AppModel) async {
        await load(using: app, page: 1, append: false)
    }

    func loadMore(using app: AppModel) async {
        guard hasMore, !isLoading else { return }
        await load(using: app, page: page + 1, append: true)
    }

    private func load(using app: AppModel, page requestedPage: Int, append: Bool) async {
        generation += 1
        let token = generation
        if isDemo {
            comments = DemoComments.all.filter { filter == .all || $0.status == (filter == .pending ? .hold : .approved) }
            pendingCount = DemoComments.all.filter { $0.status == .hold }.count
            hasMore = false
            errorMessage = nil
            page = 1
            isLoading = false
            return
        }
        guard let wordpress = app.wordpress else {
            comments = []
            pendingCount = nil
            isLoading = false
            return
        }
        isLoading = true
        defer { if token == generation { isLoading = false } }
        let requested = filter
        do {
            let result = try await wordpress.fetchComments(filter: requested, page: requestedPage, perPage: 30)
            // Eine neuere Abfrage (Neu laden, anderer Filter) hat übernommen – dieses Ergebnis verwerfen.
            guard token == generation, requested == filter else { return }
            comments = append ? comments + result.comments.filter { new in !comments.contains { $0.id == new.id } }
                              : result.comments
            page = requestedPage
            hasMore = requestedPage < result.totalPages
            if requested == .pending { pendingCount = result.total }
            errorMessage = nil
            lacksPermission = false
        } catch {
            guard token == generation, !(error is CancellationError) else { return }
            lacksPermission = WPComment.isPermissionError(error)
            errorMessage = lacksPermission
                ? "WordPress lässt dein Konto keine Kommentare verwalten. Dafür braucht der verbundene Benutzer die Rolle „Redakteur“ oder „Administrator“."
                : error.localizedDescription
            if !append { comments = [] }
        }
    }

    /// Plakette auffrischen (gedrosselt auf einmal pro Minute, außer `force`).
    func refreshPendingCount(using app: AppModel, force: Bool = false) async {
        if isDemo {
            pendingCount = DemoComments.all.filter { $0.status == .hold }.count
            return
        }
        guard let wordpress = app.wordpress else { pendingCount = nil; return }
        if !force, let last = lastCountRefresh, Date.now.timeIntervalSince(last) < 60 { return }
        lastCountRefresh = .now
        pendingCount = try? await wordpress.pendingCommentCount()
    }

    // MARK: Aktionen

    /// Öffentliche Antwort senden. Gibt die neue Antwort zurück.
    func reply(to comment: WPComment, text: String, using app: AppModel) async throws -> WPComment {
        if isDemo {
            return WPComment(id: Int.random(in: 10_000...99_999), postID: comment.postID, parentID: comment.id,
                             authorName: app.authorProfile.authorName.nonEmpty ?? "Du", authorURL: nil, date: .now,
                             status: .approved, contentHTML: "<p>\(HTMLText.escapeText(text))</p>",
                             plainText: text, link: nil, postTitle: comment.postTitle)
        }
        guard let wordpress = app.wordpress else { throw AppError.wordpressMissing }
        var reply = try await wordpress.reply(to: comment, text: text)
        reply.postTitle = comment.postTitle
        // Wer antwortet, hat den Kommentar meist gelesen und will ihn sichtbar haben – aber nicht ungefragt
        // freigeben: Das bleibt ein eigener Tipp.
        return reply
    }

    func setStatus(_ status: WPCommentStatus, for comment: WPComment, using app: AppModel) async throws {
        if !isDemo {
            guard let wordpress = app.wordpress else { throw AppError.wordpressMissing }
            _ = try await wordpress.setCommentStatus(id: comment.id, to: status)
        }
        applyLocally(comment, status: status)
    }

    func trash(_ comment: WPComment, using app: AppModel) async throws {
        if !isDemo {
            guard let wordpress = app.wordpress else { throw AppError.wordpressMissing }
            try await wordpress.trashComment(id: comment.id)
        }
        applyLocally(comment, status: .trash)
    }

    /// Nach einer Moderation: Status übernehmen, Plakette anpassen und – außer das Detail ist offen – aus der
    /// Liste nehmen, wenn er nicht mehr zum Filter passt.
    private func applyLocally(_ comment: WPComment, status: WPCommentStatus) {
        let index = comments.firstIndex { $0.id == comment.id }
        let oldStatus = index.map { comments[$0].status } ?? comment.status
        if let index {
            if Self.matches(status, filter) || viewingIDs.contains(comment.id) {
                comments[index].status = status
            } else {
                comments.remove(at: index)
            }
        }
        if let count = pendingCount {
            pendingCount = max(count + Self.pendingDelta(from: oldStatus, to: status), 0)
        }
    }

    /// Wie sich die Zahl ausstehender Kommentare durch einen Statuswechsel ändert.
    nonisolated static func pendingDelta(from old: WPCommentStatus, to new: WPCommentStatus) -> Int {
        switch (old == .hold, new == .hold) {
        case (true, false): -1
        case (false, true): 1
        default: 0
        }
    }

    nonisolated static func matches(_ status: WPCommentStatus, _ filter: WPCommentFilter) -> Bool {
        switch filter {
        case .pending: status == .hold
        case .approved: status == .approved
        case .all: status == .hold || status == .approved
        }
    }

    /// Detail geöffnet: Zeile bleibt stehen, bis es wieder zu ist.
    func beginViewing(_ id: Int) { viewingIDs.insert(id) }

    /// Detail geschlossen: Passt der Kommentar nicht mehr zum Filter, verschwindet er jetzt aus der Liste.
    func endViewing(_ id: Int) {
        viewingIDs.remove(id)
        if let index = comments.firstIndex(where: { $0.id == id }), !Self.matches(comments[index].status, filter) {
            comments.remove(at: index)
        }
    }

    /// Aktueller Stand eines Kommentars aus der Liste (nach Moderationen).
    func current(_ id: Int) -> WPComment? { comments.first { $0.id == id } }

    /// Eltern-Kommentar aus der geladenen Liste (für den Gesprächskontext).
    func parent(of comment: WPComment) -> WPComment? {
        guard let parentID = comment.parentID else { return nil }
        return comments.first { $0.id == parentID } ?? (isDemo ? DemoComments.all.first { $0.id == parentID } : nil)
    }

    /// Beim Trennen von WordPress alles vergessen.
    func reset() {
        comments = []
        pendingCount = nil
        errorMessage = nil
        lacksPermission = false
        hasMore = false
        page = 1
        generation += 1
        isLoading = false
        viewingIDs = []
    }
}

/// Beispielkommentare für Demo-Modus und Screenshots (keine echten Personen).
enum DemoComments {
    static let all: [WPComment] = [
        WPComment(id: 9001, postID: 501, parentID: nil, authorName: "Mara", authorURL: nil,
                  date: .now.addingTimeInterval(-2 * 3_600), status: .hold,
                  contentHTML: "<p>Ich bin seit Wochen am Überlegen, ob ich mir auch eine Handmühle hole. Wie lange brauchst du morgens fürs Mahlen?</p>",
                  plainText: "Ich bin seit Wochen am Überlegen, ob ich mir auch eine Handmühle hole. Wie lange brauchst du morgens fürs Mahlen?",
                  link: nil, postTitle: "Drei Monate mit der Handmühle"),
        WPComment(id: 9002, postID: 502, parentID: nil, authorName: "Jonas K.", authorURL: URL(string: "https://example.org"),
                  date: .now.addingTimeInterval(-26 * 3_600), status: .hold,
                  contentHTML: "<p>Schöner Text! Das mit dem Spazierengehen ohne Ziel kenne ich gut – bei mir ist es das Fahrrad.</p>",
                  plainText: "Schöner Text! Das mit dem Spazierengehen ohne Ziel kenne ich gut – bei mir ist es das Fahrrad.",
                  link: nil, postTitle: "Warum ich wieder mit der Kamera spazieren gehe"),
        WPComment(id: 9003, postID: 502, parentID: nil, authorName: "Billige Uhren 24", authorURL: URL(string: "https://example.com"),
                  date: .now.addingTimeInterval(-30 * 3_600), status: .hold,
                  contentHTML: "<p>Great post!!! Visit my site for cheap watches.</p>",
                  plainText: "Great post!!! Visit my site for cheap watches.",
                  link: nil, postTitle: "Warum ich wieder mit der Kamera spazieren gehe"),
        WPComment(id: 9004, postID: 503, parentID: nil, authorName: "Sabine", authorURL: nil,
                  date: .now.addingTimeInterval(-4 * 86_400), status: .approved,
                  contentHTML: "<p>Danke für die ehrliche Einschätzung, genau so etwas hab ich gesucht.</p>",
                  plainText: "Danke für die ehrliche Einschätzung, genau so etwas hab ich gesucht.",
                  link: nil, postTitle: "Ein Jahr mit dem iPad als Laptop"),
    ]
}
