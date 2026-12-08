import Foundation

/// Leere Blätter, die *dieses* Gerät per „Neuer Text“ angelegt hat (IDs lokal in den UserDefaults, nie in iCloud).
/// Nur diese darf das Aufräumen löschen – ein Blatt, das ein anderes Gerät gerade angelegt hat und dessen Inhalt
/// per iCloud noch unterwegs ist, sieht hier leer aus, ist es aber nicht.
@MainActor
enum LocalBlankSheets {
    static let storageKey = "localBlankSheets"

    private static var ids: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: storageKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: storageKey) }
    }

    static func register(_ id: UUID) { ids.insert(id.uuidString) }

    /// Hat Inhalt bekommen oder ist gelöscht – ab jetzt nie mehr Aufräum-Kandidat.
    static func forget(_ id: UUID) {
        guard ids.contains(id.uuidString) else { return }
        ids.remove(id.uuidString)
    }

    static func contains(_ id: UUID) -> Bool { ids.contains(id.uuidString) }
}

extension Draft {
    /// Hatte dieser Text nie irgendeinen Inhalt? Positivliste: *jedes* Feld, in dem etwas vom Autor, von Claude
    /// oder aus WordPress stehen kann, ist leer. Im Zweifel `false` – lieber ein leeres Blatt zu viel als ein
    /// gelöschter Text.
    var hasNeverHadContent: Bool {
        let texts = [topic, notes, personalMoment, thoughts, linksText, markdown, aiMarkdown, previousMarkdown,
                     title, excerpt, tagsText, slug, seoTitle, metaDescription, category ?? ""]
        return (phase == .briefing || phase == .editing)
            && texts.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            && outlineData == nil && extractionData == nil && critiqueData == nil && titleOptionsData == nil
            && wpPostID == nil && !wpCreatePending && scheduledAt == nil && plannedDate == nil
            && costUSD == 0
            && (attachments ?? []).isEmpty
    }

    /// Darf das Aufräumen dieses Blatt löschen? Nur von hier angelegt, nie Inhalt, kein Verlauf.
    @MainActor var isDisposableBlankSheet: Bool {
        LocalBlankSheets.contains(id) && hasNeverHadContent && !DraftHistoryStore.shared.hasVersions(for: id)
    }
}
