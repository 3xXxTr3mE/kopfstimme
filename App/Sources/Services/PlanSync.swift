import Foundation
import SwiftData
import KopfstimmeKit

extension AppModel {
    /// Hält den Redaktionsplan aktuell, wenn er erscheint:
    /// - Posts, die lokal noch „geplant“ sind, deren Termin aber vorbei ist, fragt die App in WordPress nach
    ///   (WordPress veröffentlicht sie selbst – sonst blieben sie für immer „geplant“ in der Vergangenheit).
    /// - Ist der Post-Cache älter als sechs Stunden, lädt sie ihn neu (für die „Live“-Einträge).
    /// Fehler bleiben still – der Plan zeigt dann eben den letzten bekannten Stand.
    func refreshPlan(in context: ModelContext) async {
        #if DEBUG
        if DemoData.fakesConnection { return }
        #endif
        guard let wordpress else { return }
        let now = Date.now
        let overdue = ((try? context.fetch(FetchDescriptor<Draft>())) ?? []).filter { draft in
            draft.phase == .scheduled && draft.wpPostID != nil && (draft.scheduledAt ?? .distantFuture) < now
        }
        let host = currentSiteHost
        for draft in overdue {
            guard let id = draft.wpPostID else { continue }
            // Post eines anderen Blogs: hier nicht nachfragen (die ID meint dort einen anderen Post).
            if let stored = draft.wpSiteHost, stored != host { continue }
            guard !isPipelineRunning(for: draft.id) else { continue }
            let post: WPPost
            do {
                post = try await wordpress.fetchPost(id: id)
            } catch let error as KopfstimmeError where DraftPipeline.isMissingPost(error) {
                // Ohne Blog-Vermerk (Altbestand) wissen wir nicht, ob der Post im *verbundenen* Blog fehlt
                // oder nur in einem anderen liegt – dann nichts zurücksetzen.
                guard draft.wpSiteHost != nil, isStillUntouched(draft, postID: id) else { continue }
                // In WordPress gelöscht – zurück zum lokalen Entwurf.
                draft.wpPostID = nil
                draft.wpLink = nil
                draft.scheduledAt = nil
                draft.wpSiteHost = nil
                draft.phase = draft.markdown.nonEmpty != nil ? .editing : (draft.outline != nil ? .outline : .briefing)
                continue
            } catch {
                continue
            }
            // Während des Wartens gelöscht, bearbeitet oder von einer Pipeline übernommen? Dann nichts anfassen.
            guard isStillUntouched(draft, postID: id) else { continue }
            if draft.wpSiteHost == nil {
                // Altbestand: nur übernehmen, wenn der Post erkennbar dieser ist (Link, Slug oder Titel).
                guard PostIdentity.matches(remoteTitle: post.title, remoteLink: post.link,
                                           localTitles: [draft.title, draft.wpCreateTitle, draft.displayTitle],
                                           localLink: draft.wpLink, localSlug: draft.slug) else { continue }
                draft.wpSiteHost = host
            }
            switch post.status {
            case .publish:
                draft.phase = .published
                // Das Erscheinungsdatum bleibt erhalten – sonst wanderte der Eintrag mit jeder Bearbeitung.
                draft.scheduledAt = post.date ?? draft.scheduledAt
            case .future:
                draft.scheduledAt = post.date ?? draft.scheduledAt
            case .draft, .pending, .private:
                draft.phase = .inWordPress
                draft.scheduledAt = nil
            }
        }
        if !overdue.isEmpty { try? context.save() }

        let isStale = corpusUpdatedAt.map { now.timeIntervalSince($0) > 6 * 3_600 } ?? true
        if isStale { _ = try? await refreshCorpus() }
    }

    /// Nach einem `await`: Entwurf noch da, noch derselbe Post, noch „geplant“ und keine Pipeline am Werk.
    private func isStillUntouched(_ draft: Draft, postID: Int) -> Bool {
        draft.modelContext != nil && !draft.isDeleted && draft.wpPostID == postID
            && draft.phase == .scheduled && !isPipelineRunning(for: draft.id)
    }
}
