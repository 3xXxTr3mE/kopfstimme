import Foundation
import KopfstimmeKit

/// Schlüssel für einfache Einstellungen in den UserDefaults (keine Geheimnisse!).
enum SettingsKey {
    static let styleCheck = "styleCheckEnabled"
    static let sendSEO = "sendSEOFields"
    static let onboarded = "onboardingCompleted"
    static let wordpressAppID = "wordpressAppID"
    /// Autor- und Blog-Angaben aus WordPress (kein Geheimnis, daher UserDefaults).
    static let authorProfile = "authorProfile"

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

    static var sendSEOEnabled: Bool {
        UserDefaults.standard.bool(forKey: sendSEO)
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
        case .scheduleTooSoon: "Plan den Post bitte mindestens zwei Minuten in der Zukunft – sonst nimm „Jetzt veröffentlichen“."
        }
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
