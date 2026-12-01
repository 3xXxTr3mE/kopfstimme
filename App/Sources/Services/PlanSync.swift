import Foundation
import SwiftData
import KopfstimmeKit

/// Merkt sich, wann zuletzt mit WordPress abgeglichen wurde (für die Drosselung) und ob gerade ein Lauf ist.
@MainActor
enum RemoteStatusSync {
    /// Kürzester Abstand zwischen zwei automatischen Abgleichen (Vordergrund, Fenster, Entwurf öffnen).
    static let minimumInterval: TimeInterval = 60
    /// Abstand für den regelmäßigen Abgleich, solange ein Fenster offen ist.
    static let pollInterval: Duration = .seconds(5 * 60)
    static var lastRun: Date?
    static var isRunning = false

    /// Phasen, deren Status sich in WordPress ändern kann, ohne dass die App es mitbekommt.
    static let syncedPhases: Set<Phase> = [.inWordPress, .scheduled, .published]
}

extension AppModel {
    /// Hält den Redaktionsplan aktuell, wenn er erscheint: Status aus WordPress abgleichen und – ist der Post-Cache
    /// älter als sechs Stunden – den Cache neu laden (für die „Live“-Einträge). Fehler bleiben still.
    func refreshPlan(in context: ModelContext) async {
        #if DEBUG
        if DemoData.fakesConnection { return }
        #endif
        await syncRemoteStatus(in: context, force: true)
        let isStale = corpusUpdatedAt.map { Date.now.timeIntervalSince($0) > 6 * 3_600 } ?? true
        if isStale { _ = try? await refreshCorpus() }
    }

    /// Gleicht die Phase aller Entwürfe, die schon in WordPress liegen, mit dem tatsächlichen Status ab:
    /// Hast du einen Entwurf direkt in WordPress veröffentlicht oder geplant (oder zurückgezogen), zieht die App nach.
    /// - Eine Sammelabfrage für alle Posts (nur Status, Datum, Link, Titel).
    /// - Posts anderer Blogs und Entwürfe mit laufender Pipeline bleiben unberührt.
    /// - Fehlt ein Post in der Antwort, wird er einzeln nachgefragt – erst ein 404 setzt ihn auf lokal zurück.
    /// Fehler bleiben still – dann gilt eben der letzte bekannte Stand. `force` umgeht die Drosselung.
    func syncRemoteStatus(in context: ModelContext, force: Bool = false) async {
        #if DEBUG
        if DemoData.fakesConnection { return }
        #endif
        guard let wordpress, !RemoteStatusSync.isRunning else { return }
        if !force, let last = RemoteStatusSync.lastRun,
           Date.now.timeIntervalSince(last) < RemoteStatusSync.minimumInterval { return }
        RemoteStatusSync.isRunning = true
        RemoteStatusSync.lastRun = .now
        defer { RemoteStatusSync.isRunning = false }

        let host = currentSiteHost
        let candidates = ((try? context.fetch(FetchDescriptor<Draft>())) ?? []).compactMap { draft -> Snapshot? in
            guard let id = draft.wpPostID, RemoteStatusSync.syncedPhases.contains(draft.phase) else { return nil }
            // Post eines anderen Blogs: hier nicht nachfragen (die ID meint dort einen anderen Post).
            if let stored = draft.wpSiteHost, stored != host { return nil }
            guard !isPipelineRunning(for: draft.id) else { return nil }
            return Snapshot(draft: draft, postID: id, phase: draft.phase)
        }
        guard !candidates.isEmpty else { return }

        let remote: [Int: WPPost]
        do {
            let posts = try await wordpress.fetchPostStatuses(ids: candidates.map(\.postID))
            remote = Dictionary(posts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        } catch {
            return
        }

        var changed = false
        for snapshot in candidates {
            let draft = snapshot.draft
            var post = remote[snapshot.postID]
            if post == nil {
                // Nicht in der Liste: gelöscht, im Papierkorb – oder die Liste war unvollständig. Einzeln nachfragen.
                do {
                    post = try await wordpress.fetchPost(id: snapshot.postID)
                } catch let error as KopfstimmeError where DraftPipeline.isMissingPost(error) {
                    // Ohne Blog-Vermerk (Altbestand) wissen wir nicht, ob der Post im *verbundenen* Blog fehlt
                    // oder nur in einem anderen liegt – dann nichts zurücksetzen.
                    guard draft.wpSiteHost != nil, isStillUntouched(snapshot) else { continue }
                    // In WordPress gelöscht – zurück zum lokalen Entwurf.
                    draft.wpPostID = nil
                    draft.wpLink = nil
                    draft.scheduledAt = nil
                    draft.wpSiteHost = nil
                    draft.phase = draft.markdown.nonEmpty != nil ? .editing : (draft.outline != nil ? .outline : .briefing)
                    changed = true
                    continue
                } catch {
                    continue
                }
            }
            guard let post else { continue }
            // Während des Wartens gelöscht, bearbeitet oder von einer Pipeline übernommen? Dann nichts anfassen.
            guard isStillUntouched(snapshot) else { continue }
            if draft.wpSiteHost == nil {
                // Altbestand: nur übernehmen, wenn der Post erkennbar dieser ist (Link, Slug oder Titel).
                guard PostIdentity.matches(remoteTitle: post.title, remoteLink: post.link,
                                           localTitles: [draft.title, draft.wpCreateTitle, draft.displayTitle],
                                           localLink: draft.wpLink, localSlug: draft.slug) else { continue }
                draft.wpSiteHost = host
                changed = true
            }
            if Self.apply(post, to: draft) { changed = true }
        }
        guard changed else { return }
        try? context.save()
        // Geplante Termine können sich verschoben haben oder weggefallen sein.
        PlanReminders.shared.refresh()
    }

    /// Überträgt Status, Datum und Link aus WordPress auf den Entwurf. `true`, wenn sich etwas geändert hat.
    @discardableResult
    static func apply(_ post: WPPost, to draft: Draft) -> Bool {
        let phase: Phase
        let scheduledAt: Date?
        switch post.status {
        case .publish:
            phase = .published
            // Erscheinungsdatum merken – sonst wanderte der „Live“-Eintrag im Plan mit jeder Bearbeitung.
            scheduledAt = post.date ?? draft.scheduledAt ?? .now
        case .future:
            phase = .scheduled
            scheduledAt = post.date ?? draft.scheduledAt
        case .draft, .pending, .private:
            phase = .inWordPress
            scheduledAt = nil
        }
        var changed = false
        if draft.phase != phase { draft.phase = phase; changed = true }
        if draft.scheduledAt != scheduledAt { draft.scheduledAt = scheduledAt; changed = true }
        // Nach dem Veröffentlichen wird aus `?p=123` der sprechende Permalink.
        if let link = post.link?.absoluteString, draft.wpLink != link { draft.wpLink = link; changed = true }
        return changed
    }

    /// Nach einem `await`: Entwurf noch da, noch derselbe Post, Phase unverändert und keine Pipeline am Werk.
    private func isStillUntouched(_ snapshot: Snapshot) -> Bool {
        let draft = snapshot.draft
        return draft.modelContext != nil && !draft.isDeleted && draft.wpPostID == snapshot.postID
            && draft.phase == snapshot.phase && !isPipelineRunning(for: draft.id)
    }
}

/// Stand eines Entwurfs vor der Abfrage – zum Erkennen von Änderungen während des Wartens.
@MainActor
private struct Snapshot {
    let draft: Draft
    let postID: Int
    let phase: Phase
}
