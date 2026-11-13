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
        guard let wordpress else { return }
        let now = Date.now
        let overdue = ((try? context.fetch(FetchDescriptor<Draft>())) ?? []).filter { draft in
            draft.phase == .scheduled && draft.wpPostID != nil && (draft.scheduledAt ?? .distantFuture) < now
        }
        for draft in overdue {
            guard let id = draft.wpPostID, let post = try? await wordpress.fetchPost(id: id) else { continue }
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
}
