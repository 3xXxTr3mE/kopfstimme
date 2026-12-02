import Foundation
import SwiftData
import KopfstimmeKit

/// Das gelernte Stil-Dossier (synchronisiert per iCloud).
@Model
final class StyleProfile {
    var id: UUID = UUID()
    var dossierData: Data?
    var corpusUpdatedAt: Date?
    var postCount: Int = 0
    /// Das Dossier gehört zu einem anderen Blog (Verbindung gewechselt) → neu lernen anbieten.
    var needsRelearn: Bool = false
    /// Host des Blogs, aus dem das Dossier gelernt wurde (leer = unbekannt, z. B. ältere Daten).
    var blogHost: String = ""

    init() {
        self.id = UUID()
    }
}

extension StyleProfile {
    var dossier: StyleDossier? {
        get { JSONCoding.decode(StyleDossier.self, from: dossierData) }
        set { dossierData = JSONCoding.encode(newValue) }
    }

    /// Liefert das aktuelle Profil oder legt eins an.
    ///
    /// iCloud kann Duplikate erzeugen (z. B. wenn vor dem ersten Import lokal eins angelegt wurde). Gewinner ist
    /// deterministisch: höchste Dossier-Version, dann jüngstes Dossier, dann kleinste ID. Lernnotizen und
    /// Lieblingsbeispiele der übrigen werden übernommen, die Duplikate gelöscht.
    @MainActor
    static func current(in context: ModelContext) -> StyleProfile {
        let all = (try? context.fetch(FetchDescriptor<StyleProfile>())) ?? []
        guard !all.isEmpty else {
            let profile = StyleProfile()
            context.insert(profile)
            return profile
        }
        let sorted = all.sorted(by: isPreferred)
        let winner = sorted[0]
        let extras = sorted.dropFirst()
        guard !extras.isEmpty else { return winner }

        if var merged = winner.dossier {
            for extra in extras {
                guard let other = extra.dossier else { continue }
                for note in other.learnings where !merged.learnings.contains(note) { merged.learnings.append(note) }
                for id in other.examplePostIDs where !merged.examplePostIDs.contains(id) { merged.examplePostIDs.append(id) }
            }
            if merged != winner.dossier { winner.dossier = merged }
        } else if let firstWithDossier = extras.first(where: { $0.dossier != nil }) {
            winner.dossierData = firstWithDossier.dossierData
        }
        if winner.blogHost.isEmpty, let host = extras.first(where: { !$0.blogHost.isEmpty })?.blogHost {
            winner.blogHost = host
        }
        winner.needsRelearn = winner.needsRelearn || extras.contains(where: \.needsRelearn)
        for extra in extras { context.delete(extra) }
        try? context.save()
        return winner
    }

    /// Strenge, stabile Ordnung für die Duplikat-Auflösung.
    private static func isPreferred(_ lhs: StyleProfile, _ rhs: StyleProfile) -> Bool {
        let l = lhs.dossier, r = rhs.dossier
        if (l != nil) != (r != nil) { return l != nil }
        if let l, let r {
            if l.version != r.version { return l.version > r.version }
            if l.updatedAt != r.updatedAt { return l.updatedAt > r.updatedAt }
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}
