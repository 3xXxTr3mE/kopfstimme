import Foundation

/// Zustandsbehafteter Parser für die Server-Sent Events von /v1/messages.
///
/// Arbeitet zeilenweise und ist unabhängig von Leerzeilen (URLSession.AsyncBytes.lines
/// überspringt sie): jede `data:`-Zeile enthält ein vollständiges JSON-Objekt mit `type`.
public struct ClaudeSSEParser: Sendable {
    private var startUsage = Usage()
    private var deltaUsage = Usage()
    private var stopReason: String?
    /// Nur bei `stop_reason == "refusal"` befüllt.
    public private(set) var stopDetails: StopDetails?
    private var finished = false
    /// Bereits ans Kosten-Hauptbuch gemeldeter Stand (siehe `takeUnbilledUsage`).
    private var billedUsage = Usage()

    public init() {}

    /// Verarbeitet eine Zeile des Streams und liefert die daraus entstehenden Events.
    public mutating func consume(line rawLine: String) throws -> [StreamEvent] {
        var line = Substring(rawLine)
        if line.hasSuffix("\r") { line = line.dropLast() }
        guard line.hasPrefix("data:") else { return [] }   // event:, id:, Kommentare, Leerzeilen
        var payload = line.dropFirst(5)
        if payload.first == " " { payload = payload.dropFirst() }
        return try handle(json: String(payload))
    }

    /// Bisher bekannter Verbrauch (message_start, ggf. von message_delta überholt – dessen Zähler sind kumulativ).
    public var knownUsage: Usage {
        Usage(
            inputTokens: max(startUsage.inputTokens, deltaUsage.inputTokens),
            outputTokens: max(startUsage.outputTokens, deltaUsage.outputTokens),
            cacheReadInputTokens: max(startUsage.cacheReadInputTokens, deltaUsage.cacheReadInputTokens),
            cacheCreationInputTokens: max(startUsage.cacheCreationInputTokens, deltaUsage.cacheCreationInputTokens)
        )
    }

    /// Noch nicht gebuchter Verbrauch seit dem letzten Aufruf (nie negativ). Der Client bucht so schon den
    /// message_start-Stand sofort – auch abgebrochene Streams werden abgerechnet – und später nur noch das Delta.
    public mutating func takeUnbilledUsage() -> Usage {
        let known = knownUsage
        let delta = Usage(
            inputTokens: max(0, known.inputTokens - billedUsage.inputTokens),
            outputTokens: max(0, known.outputTokens - billedUsage.outputTokens),
            cacheReadInputTokens: max(0, known.cacheReadInputTokens - billedUsage.cacheReadInputTokens),
            cacheCreationInputTokens: max(0, known.cacheCreationInputTokens - billedUsage.cacheCreationInputTokens)
        )
        billedUsage = known
        return delta
    }

    /// Der zuletzt gemeldete stop_reason.
    public var lastStopReason: String? { stopReason }

    /// Am Ende des Byte-Streams aufrufen. Fehlt `message_stop`, ist der Stream abgerissen → Fehler.
    public mutating func finish() throws -> [StreamEvent] {
        guard finished else {
            throw KopfstimmeError.incomplete("Die Verbindung zu Claude ist mitten in der Antwort abgerissen.")
        }
        return []
    }

    /// Bequemer Einstieg für Tests: kompletten SSE-Text parsen.
    public static func parse(_ text: String) throws -> [StreamEvent] {
        var parser = ClaudeSSEParser()
        var events: [StreamEvent] = []
        let normalized = RegexText.normalizeNewlines(text)
        for line in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            events += try parser.consume(line: String(line))
        }
        events += try parser.finish()
        return events
    }

    // MARK: - Intern

    private struct Payload: Decodable {
        struct Message: Decodable { let usage: Usage? }
        struct Delta: Decodable {
            let type: String?
            let text: String?
            let stopReason: String?
            let stopDetails: StopDetails?
            enum CodingKeys: String, CodingKey {
                case type, text
                case stopReason = "stop_reason"
                case stopDetails = "stop_details"
            }
        }
        struct APIError: Decodable { let type: String?; let message: String? }

        let type: String
        let message: Message?
        let delta: Delta?
        let usage: Usage?
        let error: APIError?
    }

    private mutating func handle(json: String) throws -> [StreamEvent] {
        guard !json.isEmpty,
              let payload = try? JSONDecoder().decode(Payload.self, from: Data(json.utf8)) else { return [] }
        switch payload.type {
        case "message_start":
            if let usage = payload.message?.usage { startUsage = usage }
            return []
        case "content_block_delta":
            if payload.delta?.type == "text_delta", let text = payload.delta?.text, !text.isEmpty {
                return [.textDelta(text)]
            }
            return []
        case "message_delta":
            if let reason = payload.delta?.stopReason { stopReason = reason }
            if let details = payload.delta?.stopDetails { stopDetails = details }
            if let usage = payload.usage { deltaUsage = usage }
            return []
        case "message_stop":
            return finished ? [] : finalEvents()
        case "error":
            throw KopfstimmeError.claude(type: payload.error?.type ?? "error",
                                         message: payload.error?.message ?? "Unbekannter Fehler im Stream")
        default:
            return []   // ping, content_block_start/stop, …
        }
    }

    private mutating func finalEvents() -> [StreamEvent] {
        finished = true
        return [.usage(knownUsage), .stop(reason: stopReason)]
    }
}
