import Foundation
import KopfstimmeKit

/// Schlüssel für einfache Einstellungen in den UserDefaults (keine Geheimnisse!).
enum SettingsKey {
    static let styleCheck = "styleCheckEnabled"
    static let onboarded = "onboardingCompleted"
    static let wordpressAppID = "wordpressAppID"
    /// Autor- und Blog-Angaben aus WordPress (kein Geheimnis, daher UserDefaults).
    static let authorProfile = "authorProfile"
    /// Erinnerungen an vorgemerkte Tage (je Gerät, nicht synchronisiert).
    static let planReminders = "planRemindersEnabled"
    /// Uhrzeit der Erinnerung in Minuten seit Mitternacht (Standard 9:00).
    static let planReminderMinutes = "planReminderMinutes"
    /// Zusätzlich Bescheid geben, wenn ein in WordPress geplanter Post erscheinen sollte.
    static let planPublishReminders = "planPublishRemindersEnabled"
    /// Darstellung: Grund (`ThemeGround`) und Akzent (`ThemeAccent`), je Gerät.
    static let themeGround = "themeGround"
    static let themeAccent = "themeAccent"

    static var storedAuthorProfile: AuthorProfile? {
        get {
            guard let data = UserDefaults.standard.data(forKey: authorProfile) else { return nil }
            return try? JSONDecoder().decode(AuthorProfile.self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: authorProfile)
            } else {
                UserDefaults.standard.removeObject(forKey: authorProfile)
            }
        }
    }

    static var styleCheckEnabled: Bool {
        UserDefaults.standard.object(forKey: styleCheck) as? Bool ?? true
    }

    /// Standard für neue Posts: per Jetpack-Newsletter an Abonnenten mailen (je Gerät).
    static let publishEmailSubscribers = "publishEmailSubscribers"
    /// Standard für neue Posts: per „Share on Mastodon“ teilen (je Gerät).
    static let publishShareMastodon = "publishShareMastodon"
    /// Was der verbundene Blog per REST annimmt (Cache, kein Geheimnis).
    static let siteFeatures = "wordpressSiteFeatures"

    static var storedSiteFeatures: WPSiteFeatures? {
        get {
            guard let data = UserDefaults.standard.data(forKey: siteFeatures) else { return nil }
            return try? JSONDecoder().decode(WPSiteFeatures.self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: siteFeatures)
            } else {
                UserDefaults.standard.removeObject(forKey: siteFeatures)
            }
        }
    }

    static var defaultPublishOptions: PublishOptions {
        let defaults = UserDefaults.standard
        return PublishOptions(emailSubscribers: defaults.object(forKey: publishEmailSubscribers) as? Bool ?? true,
                              shareOnMastodon: defaults.object(forKey: publishShareMastodon) as? Bool ?? true)
    }

    /// Stabile App-ID für die WordPress-Anwendungspasswort-Freigabe.
    static var wordpressAppUUID: UUID {
        if let raw = UserDefaults.standard.string(forKey: wordpressAppID), let id = UUID(uuidString: raw) {
            return id
        }
        let id = UUID()
        UserDefaults.standard.set(id.uuidString, forKey: wordpressAppID)
        return id
    }
}

/// Newsletter/Mastodon je Entwurf. Bewusst in den UserDefaults (je Gerät) statt im synchronisierten Modell:
/// Ein neues SwiftData-Feld bräuchte ein neues CloudKit-Schema. Der Bestätigungsdialog nennt deshalb immer,
/// was beim Erscheinen passiert.
enum PublishOptionsStore {
    private static func key(_ id: UUID) -> String { "publishOptions.\(id.uuidString)" }

    static func options(for id: UUID) -> PublishOptions {
        guard let data = UserDefaults.standard.data(forKey: key(id)),
              let stored = try? JSONDecoder().decode(PublishOptions.self, from: data) else {
            return SettingsKey.defaultPublishOptions
        }
        return stored
    }

    static func set(_ options: PublishOptions, for id: UUID) {
        if let data = try? JSONEncoder().encode(options) { UserDefaults.standard.set(data, forKey: key(id)) }
    }

    static func remove(for id: UUID) {
        UserDefaults.standard.removeObject(forKey: key(id))
    }
}

/// App-eigene Fehler mit freundlichen deutschen Texten.
enum AppError: LocalizedError {
    case claudeMissing
    case wordpressMissing
    case noOutline
    case emptyDraft
    case nothingToLearn
    case passageNotFound
    case wordpressRejected
    case invalidSite
    case alreadyLive
    case remotePrivate
    case noLongerLive
    case postGone
    case scheduleTooSoon
    case draftTruncated
    /// Schreiben mittendrin abgebrochen – der angefangene Text steht im Editor, ist aber unvollständig.
    case draftInterrupted(String)
    /// Ein Foto hat weder Daten (noch nicht aus iCloud geladen) noch eine bereits hochgeladene Fassung.
    case imageNotSynced(Int)
    /// Der Post gehört zu einem anderen Blog als dem gerade verbundenen.
    /// Host des Blogs, zu dem der Post gehört (`nil` = Zuordnung unklar, Altbestand).
    case blogChanged(String?)
    /// Schritt passt nicht zur Phase (z. B. Sortieren, wenn schon Text da ist).
    case notInBriefing
    /// Die Key-Prüfung ging gerade nicht (Netz, Überlastung) – der Key kann trotzdem stimmen.
    case keyCheckUnavailable(String)
    /// „Gedanken sortieren“ ohne Gedanken.
    case noThoughts

    var errorDescription: String? {
        switch self {
        case .claudeMissing: "Mir fehlt noch dein Claude-API-Key. Trag ihn in den Einstellungen ein."
        case .wordpressMissing: "WordPress ist noch nicht verbunden. Das geht in den Einstellungen."
        case .noOutline: "Erst brauchen wir eine Gliederung."
        case .emptyDraft: "Da steht noch kein Text drin."
        case .nothingToLearn: "Du hast noch nichts am KI-Text geändert – da gibt's nichts zu lernen."
        case .passageNotFound: "Den Absatz finde ich nicht mehr – hast du ihn inzwischen geändert?"
        case .wordpressRejected: "WordPress hat die Verbindung nicht freigegeben. Versuch's noch mal oder nimm ein Anwendungspasswort."
        case .invalidSite: "Das sieht nicht nach einer Blog-Adresse aus. Probier z. B. „mein-blog.de“."
        case .alreadyLive: "Der Post ist in WordPress inzwischen veröffentlicht oder geplant. Ich hab nichts geändert – nimm „Änderungen übernehmen…“, wenn du ihn aktualisieren willst."
        case .remotePrivate: "Der Post ist in WordPress auf „Privat“ gestellt. Ich lass ihn lieber in Ruhe – ändere den Status bitte direkt in WordPress."
        case .noLongerLive: "Der Post ist in WordPress nicht mehr öffentlich. Ich hab nichts geändert und den Status hier angepasst."
        case .postGone: "Den Post gibt's in WordPress nicht mehr. Ich hab ihn hier wieder zum Entwurf gemacht – schick ihn einfach neu rüber."
        case .draftTruncated: "Der Text ist länger geworden, als Claude in einem Rutsch schreiben konnte, und wurde abgeschnitten. Er steht trotzdem im Editor – kürz das Briefing oder lass ihn neu schreiben. Stil-Check und Metadaten hab ich übersprungen."
        case .draftInterrupted(let reason): "Claude ist mittendrin ausgestiegen (\(reason)). Der angefangene Text steht im Editor, ist aber unvollständig – „Rückgängig“ holt deine vorherige Fassung zurück, oder lass ihn neu schreiben."
        case .imageNotSynced(let number): "Foto \(number) ist noch nicht von iCloud geladen. Warte kurz, bis es auf diesem Gerät angekommen ist, und schick den Post dann noch mal – ohne das Foto schicke ich lieber nichts."
        case .blogChanged(let host?): "Der Post gehört zu \(host), nicht zum gerade verbundenen Blog. Ich hab nichts geändert – verbinde \(host) wieder oder leg ihn in den Details als neuen Post an."
        case .blogChanged(nil): "Ich bin nicht sicher, ob der Post in WordPress noch zu diesem Entwurf gehört (Titel und Link passen nicht). Ich hab nichts geändert – prüf ihn in WordPress oder leg ihn in den Details als neuen Post an."
        case .notInBriefing: "Das geht an dieser Stelle nicht mehr – sonst würde ich deine Gliederung, deinen Text oder den Stand in WordPress überschreiben."
        case .keyCheckUnavailable(let reason): "Konnte deinen Key gerade nicht prüfen (\(reason)). Am Key liegt's vermutlich nicht – versuch's gleich noch mal."
        case .noThoughts: "Da stehen noch keine Gedanken drin – tipp oder sprich einfach los, was dir durch den Kopf geht."
        case .scheduleTooSoon: "Plan den Post bitte mindestens zwei Minuten in der Zukunft – sonst nimm „Jetzt veröffentlichen“."
        }
    }
}

/// Stabile, zufällige Kennung dieser Installation (kein Geheimnis, nicht synchronisiert).
enum DeviceIdentity {
    private static let key = "deviceIdentity"

    static var id: String {
        if let stored = UserDefaults.standard.string(forKey: key), !stored.isEmpty { return stored }
        let fresh = UUID().uuidString
        UserDefaults.standard.set(fresh, forKey: key)
        return fresh
    }
}

/// Liefert eine menschenlesbare Meldung für beliebige Fehler (nie Geheimnisse).
func userMessage(for error: Error) -> String {
    if let localized = error as? LocalizedError, let text = localized.errorDescription {
        return text
    }
    return error.localizedDescription
}

/// Erkennt Abbrüche, die keine Fehlermeldung verdienen.
func isCancellation(_ error: Error) -> Bool {
    if error is CancellationError { return true }
    if let kit = error as? KopfstimmeError, kit == .cancelled { return true }
    if let url = error as? URLError, url.code == .cancelled { return true }
    return false
}

/// Kleine Markdown-Werkzeuge für Editor und Vorschau.
enum MarkdownTools {
    /// Umschreibbare Absätze (ohne Überschriften, Bilder und Trennlinien).
    static func paragraphs(in markdown: String) -> [String] {
        markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map(\.trimmed)
            .filter { block in
                !block.isEmpty && !block.hasPrefix("#") && !block.hasPrefix("![") && block != "---"
            }
    }

    /// Bereich des umschreibbaren Absatzes Nr. `index` (Zählung wie `paragraphs(in:)`), sofern er noch
    /// `text` lautet. Sucht nicht nach Teilstrings – „Danke.“ trifft so nie die Mitte eines anderen Absatzes,
    /// und bei zwei gleichen Absätzen genau den gewählten.
    static func paragraphRange(index: Int, text: String, in markdown: String) -> Range<String.Index>? {
        var count = 0
        var blockStart = markdown.startIndex
        while blockStart <= markdown.endIndex {
            let separator = markdown.range(of: "\n\n", range: blockStart..<markdown.endIndex)
            let blockEnd = separator?.lowerBound ?? markdown.endIndex
            let block = markdown[blockStart..<blockEnd]
            let trimmed = block.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !trimmed.hasPrefix("#"), !trimmed.hasPrefix("!["), trimmed != "---" {
                if count == index {
                    guard trimmed == text,
                          let first = block.firstIndex(where: { !$0.isWhitespace }),
                          let last = block.lastIndex(where: { !$0.isWhitespace }) else { return nil }
                    return first..<markdown.index(after: last)
                }
                count += 1
            }
            guard let separator else { break }
            blockStart = separator.upperBound
        }
        return nil
    }

    /// Entfernt eine führende `# Titel`-Zeile – der Titel geht separat an WordPress.
    static func strippingLeadingTitle(_ markdown: String) -> String {
        let text = markdown.trimmed
        guard text.hasPrefix("# ") else { return markdown }
        guard let newline = text.firstIndex(of: "\n") else { return "" }
        return String(text[text.index(after: newline)...]).trimmed
    }

    static func wordCount(_ text: String) -> Int {
        text.split { $0.isWhitespace || $0.isNewline }.count
    }
}
