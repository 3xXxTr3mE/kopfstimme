import Foundation

/// Gemeinsamer Fehlertyp aller Kit-Module.
public enum KopfstimmeError: Error, LocalizedError, Sendable, Equatable {
    case missingCredentials
    case invalidURL(String)
    case http(status: Int, message: String)
    case decoding(String)
    case claude(type: String, message: String)
    case wordpress(code: String, message: String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .missingCredentials:
            return "Zugangsdaten fehlen. Hinterleg deinen Claude-Key bzw. dein WordPress-App-Passwort in den Einstellungen."
        case .invalidURL(let value):
            return "Die Adresse „\(value)“ ist ungültig."
        case .http(let status, let message):
            switch status {
            case 401, 403:
                return "Zugriff verweigert (\(status)). Prüf deine Zugangsdaten."
            case 404:
                return "Nicht gefunden (404). Stimmt die Adresse?"
            case 429:
                return "Zu viele Anfragen (429). Warte kurz und versuch es nochmal."
            case 500...599:
                return "Der Server hat ein Problem (\(status)). Versuch es später nochmal."
            default:
                let detail = message.isEmpty ? "" : ": \(message)"
                return "Der Server hat mit Fehler \(status) geantwortet\(detail)"
            }
        case .decoding(let message):
            return "Die Antwort konnte nicht gelesen werden: \(message)"
        case .claude(let type, let message):
            switch type {
            case "authentication_error":
                return "Claude kennt deinen API-Key nicht. Prüf ihn in den Einstellungen."
            case "permission_error":
                return "Dein API-Key darf das nicht: \(message)"
            case "rate_limit_error":
                return "Claude bremst gerade (Rate-Limit). Warte kurz und versuch es nochmal."
            case "overloaded_error":
                return "Claude ist gerade überlastet. Versuch es gleich nochmal."
            case "request_too_large":
                return "Die Anfrage ist zu groß – vielleicht zu viele oder zu große Anhänge?"
            default:
                return "Claude meldet einen Fehler (\(type)): \(message)"
            }
        case .wordpress(let code, let message):
            let text = HTMLText.decodeEntities(message)
            return "WordPress meldet: \(text) (\(code))"
        case .cancelled:
            return "Abgebrochen."
        }
    }
}
