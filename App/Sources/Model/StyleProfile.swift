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

    init() {
        self.id = UUID()
    }
}

extension StyleProfile {
    var dossier: StyleDossier? {
        get { JSONCoding.decode(StyleDossier.self, from: dossierData) }
        set { dossierData = JSONCoding.encode(newValue) }
    }

    /// Liefert das aktuelle Profil oder legt eins an. Bei iCloud-Duplikaten gewinnt die höchste Version.
    @MainActor
    static func current(in context: ModelContext) -> StyleProfile {
        let all = (try? context.fetch(FetchDescriptor<StyleProfile>())) ?? []
        if let best = all.max(by: { ($0.dossier?.version ?? 0) < ($1.dossier?.version ?? 0) }) {
            return best
        }
        let profile = StyleProfile()
        context.insert(profile)
        return profile
    }
}
