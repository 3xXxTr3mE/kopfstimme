import Foundation

/// Zustandsbehafteter Parser für die Server-Sent Events von /v1/messages.
///
/// Arbeitet zeilenweise und ist unabhängig von Leerzeilen (URLSession.AsyncBytes.lines
/// überspringt sie): jede `data:`-Zeile enthält ein vollständiges JSON-Objekt mit `type`.
public struct ClaudeSSEParser: Sendable {
    private var startUsage = Usage()
    private var deltaUsage = Usage()
    private var stopReason: String?
    private var sawMessageDelta = false
    private var finished = false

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

    /// Am Ende des Byte-Streams aufrufen. Liefert Usage/Stop nach, falls `message_stop` fehlte.
    public mutating func finish() -> [StreamEvent] {
        guard !finished, sawMessageDelta else { return [] }
        return finalEvents()
    }

    /// Bequemer Einstieg für Tests: kompletten SSE-Text parsen.
    public static func parse(_ text: String) throws -> [StreamEvent] {
        var parser = ClaudeSSEParser()
        var events: [StreamEvent] = []
        let normalized = RegexText.normalizeNewlines(text)
        for line in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            events += try parser.consume(line: String(line))
        }
        events += parser.finish()
        return events
    }

    // MARK: - Intern

    private struct Payload: Decodable {
        struct Message: Decodable { let usage: Usage? }
        struct Delta: Decodable {
            let type: String?
            let text: String?
            let stopReason: String?
            enum CodingKeys: String, CodingKey {
                case type, text
                case stopReason = "stop_reason"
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
            sawMessageDelta = true
            if let reason = payload.delta?.stopReason { stopReason = reason }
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
        let usage = Usage(
            inputTokens: max(startUsage.inputTokens, deltaUsage.inputTokens),
            outputTokens: max(startUsage.outputTokens, deltaUsage.outputTokens),
            cacheReadInputTokens: max(startUsage.cacheReadInputTokens, deltaUsage.cacheReadInputTokens),
            cacheCreationInputTokens: max(startUsage.cacheCreationInputTokens, deltaUsage.cacheCreationInputTokens)
        )
        return [.usage(usage), .stop(reason: stopReason)]
    }
}
