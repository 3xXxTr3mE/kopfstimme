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
    /// Claude hat die Anfrage abgelehnt (stop_reason "refusal").
    case refusal(category: String?, explanation: String?)
    /// Antwort unvollständig (max_tokens erreicht oder Stream ohne message_stop beendet).
    case incomplete(String)
    /// Blog nur per http erreichbar – App-Passwörter gehen nur über https.
    case insecureSite(String)
    /// Die WordPress-Freigabe kam von einer anderen Adresse als angefragt.
    case siteMismatch(expected: String, actual: String)
    /// „Kopf ausleeren“ ohne Gedanken (leer oder nur Leerzeichen) – es wurde nichts an Claude geschickt.
    case noThoughts
    /// Co-Autor: Die markierte Stelle steht nicht (mehr) im Text – es wurde nichts ersetzt.
    case passageNotFound
    /// Co-Autor: Die markierte Stelle kommt mehrfach im Text vor und ist ohne Position nicht eindeutig.
    case ambiguousPassage
    /// Co-Autor: Die Antwort ist leer oder passt nicht zum Auftrag (z. B. viel kürzer als der Text) – nichts ersetzt.
    case implausibleResult(String)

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
        case .refusal(_, let explanation):
            var text = "Claude hat diese Anfrage abgelehnt."
            if let explanation, !explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                text += " Begründung: \(explanation)"
            } else {
                text += " Formulier das Briefing etwas anders und versuch es nochmal."
            }
            return text
        case .incomplete(let detail):
            return "Die Antwort ist unvollständig: \(detail)"
        case .insecureSite(let host):
            return "„\(host)“ ist nur per http erreichbar. Kopfstimme verbindet sich aus Sicherheitsgründen nur über https – richte bitte ein SSL-Zertifikat ein."
        case .siteMismatch(let expected, let actual):
            return "Die Freigabe kam von „\(actual)“, angefragt war aber „\(expected)“. Aus Sicherheitsgründen hab ich nichts gespeichert."
        case .noThoughts:
            return "Da steht noch nichts. Tipp oder sprich erst ein paar Gedanken ein."
        case .passageNotFound:
            return "Die markierte Stelle hat sich inzwischen geändert. Markier sie bitte noch mal."
        case .ambiguousPassage:
            return "Die markierte Stelle steht mehrfach im Text. Markier sie bitte noch mal direkt im Text."
        case .implausibleResult(let detail):
            return "Claudes Vorschlag sah nicht vollständig aus, deshalb hab ich nichts geändert. \(detail)"
        }
    }
}
