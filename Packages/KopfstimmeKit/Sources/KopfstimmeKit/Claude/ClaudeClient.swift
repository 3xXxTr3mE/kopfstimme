import Foundation

public actor ClaudeClient {
    let apiKey: String
    let session: URLSession
    let baseURL: URL
    /// Wiederholungen bei 408/409/429/5xx/overloaded_error und Netzabbrüchen.
    let maxRetries: Int
    let retryBaseDelay: Duration

    /// Beta-Header für den serverseitigen Fallback bei Ablehnungen (Opus/Sonnet).
    public static let refusalFallbackBeta = "server-side-fallback-2026-07-01"

    /// Laufendes Kosten-Hauptbuch über alle Aufrufe dieses Clients (send, sendJSON, stream).
    public private(set) var totalUsage: Usage = Usage()
    public private(set) var totalCostUSD: Double = 0

    public init(apiKey: String, session: URLSession = .shared,
                baseURL: URL = URL(string: "https://api.anthropic.com")!,
                maxRetries: Int = 2, retryBaseDelay: Duration = .seconds(1)) {
        self.apiKey = apiKey
        self.session = session
        self.baseURL = baseURL
        self.maxRetries = max(0, maxRetries)
        self.retryBaseDelay = retryBaseDelay
    }

    /// Schickt die Anfrage (mit Wiederholungen bei vorübergehenden Fehlern).
    /// Wirft `.refusal`, wenn Claude ablehnt. `max_tokens` und `pause_turn` prüft der Aufrufer
    /// (`MessagesResponse.isTruncated`, `sendResolvingPauses`).
    public func send(_ request: MessagesRequest) async throws -> MessagesResponse {
        let urlRequest = try makeURLRequest(for: request, stream: false)
        var attempt = 0
        while true {
            let data: Data
            let http: HTTPURLResponse
            do {
                (data, http) = try await HTTP.perform(urlRequest, session: session)
            } catch {
                if attempt < maxRetries, Self.isRetryableNetworkError(error) {
                    attempt += 1
                    try await pause(before: attempt, retryAfter: nil)
                    continue
                }
                throw error
            }
            guard (200..<300).contains(http.statusCode) else {
                let error = Self.apiError(data: data, status: http.statusCode)
                if attempt < maxRetries, Self.isRetryable(status: http.statusCode, error: error) {
                    attempt += 1
                    try await pause(before: attempt, retryAfter: http.value(forHTTPHeaderField: "retry-after"))
                    continue
                }
                throw error
            }
            let response = try Self.decodeResponse(data)
            record(response.usage, model: request.model)
            if response.stopReason == StopReason.refusal {
                throw KopfstimmeError.refusal(category: response.stopDetails?.category,
                                              explanation: response.stopDetails?.explanation)
            }
            return response
        }
    }

    /// Wie `send`, setzt aber nach `pause_turn` (Server-Tool-Schleife pausiert, z. B. web_fetch) fort,
    /// indem die bisherigen Antwort-Blöcke als Assistant-Nachricht angehängt werden.
    /// Der Text aller Teilantworten wird verkettet, die Usage summiert.
    public func sendResolvingPauses(_ request: MessagesRequest, maxContinuations: Int = 4) async throws -> MessagesResponse {
        var current = request
        var response = try await send(current)
        var text = response.text
        var usage = response.usage
        var continuations = 0
        while response.stopReason == StopReason.pauseTurn {
            guard continuations < maxContinuations else {
                throw KopfstimmeError.incomplete("Claude hat die Recherche nach mehreren Anläufen nicht abgeschlossen.")
            }
            continuations += 1
            current.messages.append(ChatMessage(role: .assistant, content: response.content.map(ContentBlock.raw)))
            response = try await send(current)
            text += response.text
            usage = usage + response.usage
        }
        return MessagesResponse(text: text, stopReason: response.stopReason, usage: usage,
                                content: response.content, stopDetails: response.stopDetails)
    }

    private func pause(before attempt: Int, retryAfter: String?) async throws {
        do {
            try await Task.sleep(for: Self.retryDelay(attempt: attempt, retryAfter: retryAfter, base: retryBaseDelay))
        } catch {
            throw KopfstimmeError.cancelled
        }
    }

    /// 408/409/429/5xx (inkl. 529) und `overloaded_error` sind vorübergehend.
    public static func isRetryable(status: Int, error: KopfstimmeError?) -> Bool {
        if [408, 409, 429].contains(status) || (500...599).contains(status) { return true }
        if case .claude(let type, _)? = error, type == "overloaded_error" || type == "rate_limit_error" || type == "api_error" {
            return true
        }
        return false
    }

    static func isRetryableNetworkError(_ error: any Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        return [.timedOut, .networkConnectionLost, .cannotConnectToHost, .notConnectedToInternet,
                .dnsLookupFailed, .cannotFindHost].contains(urlError.code)
    }

    /// Exponentielles Backoff (base, 2·base, …), `retry-after` (Sekunden) hat Vorrang, gedeckelt auf 60 s.
    static func retryDelay(attempt: Int, retryAfter: String?, base: Duration) -> Duration {
        if let header = retryAfter?.trimmingCharacters(in: .whitespaces), let seconds = Double(header), seconds >= 0 {
            return .milliseconds(Int(min(seconds, 60) * 1_000))
        }
        let factor = 1 << max(0, min(attempt - 1, 5))
        return base * factor
    }

    /// Setzt `totalUsage` und `totalCostUSD` auf null zurück.
    public func resetLedger() {
        totalUsage = Usage()
        totalCostUSD = 0
    }

    private func record(_ usage: Usage, model: ClaudeModel) {
        totalUsage = totalUsage + usage
        totalCostUSD += usage.estimatedCostUSD(model: model)
    }

    /// Server-Sent Events von /v1/messages mit "stream": true
    public nonisolated func stream(_ request: MessagesRequest) -> AsyncThrowingStream<StreamEvent, Error> {
        let session = self.session
        let model = request.model
        let maxRetries = self.maxRetries
        let retryBaseDelay = self.retryBaseDelay
        let built: Result<URLRequest, any Error> = Result { try self.makeURLRequest(for: request, stream: true) }
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let urlRequest = try built.get()
                    var attempt = 0
                    var bytes: URLSession.AsyncBytes
                    while true {
                        let stream: URLSession.AsyncBytes
                        let response: URLResponse
                        do {
                            (stream, response) = try await session.bytes(for: urlRequest)
                        } catch {
                            // Netzfehler vor dem ersten Byte: wie in `send` wiederholen.
                            guard attempt < maxRetries, ClaudeClient.isRetryableNetworkError(error) else { throw error }
                            attempt += 1
                            try await Task.sleep(for: ClaudeClient.retryDelay(attempt: attempt, retryAfter: nil,
                                                                              base: retryBaseDelay))
                            continue
                        }
                        guard let http = response as? HTTPURLResponse else {
                            throw KopfstimmeError.http(status: 0, message: "Keine HTTP-Antwort")
                        }
                        if (200..<300).contains(http.statusCode) {
                            bytes = stream
                            break
                        }
                        var body = Data()
                        for try await byte in stream { body.append(byte) }
                        let error = ClaudeClient.apiError(data: body, status: http.statusCode)
                        // Nur wiederholen, solange noch kein Text geflossen ist (hier: Fehler vor dem Stream).
                        guard attempt < maxRetries, ClaudeClient.isRetryable(status: http.statusCode, error: error) else {
                            throw error
                        }
                        attempt += 1
                        try await Task.sleep(for: ClaudeClient.retryDelay(
                            attempt: attempt, retryAfter: http.value(forHTTPHeaderField: "retry-after"), base: retryBaseDelay))
                    }
                    var parser = ClaudeSSEParser()
                    // Verbrauch inkrementell buchen (message_start sofort, danach nur Deltas), damit auch
                    // abgebrochene oder abgerissene Streams im Hauptbuch landen. Das `.usage`-Event am Ende
                    // trägt weiterhin die Gesamtsumme und wird nicht noch einmal gebucht.
                    func bill() async {
                        let usage = parser.takeUnbilledUsage()
                        if usage != Usage() { await self.record(usage, model: model) }
                    }
                    do {
                        for try await line in bytes.lines {
                            try Task.checkCancellation()
                            let events = try parser.consume(line: line)
                            await bill()
                            for event in events { continuation.yield(event) }
                        }
                        try Task.checkCancellation()
                        for event in try parser.finish() { continuation.yield(event) }
                    } catch {
                        await bill()
                        throw error
                    }
                    if parser.lastStopReason == StopReason.refusal {
                        throw KopfstimmeError.refusal(category: parser.stopDetails?.category,
                                                      explanation: parser.stopDetails?.explanation)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: HTTP.mapError(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Strukturierte Antwort: send mit jsonSchema, dann JSONDecoder auf den Text.
    public func sendJSON<T: Decodable & Sendable>(_ request: MessagesRequest, as type: T.Type) async throws -> T {
        let response = try await send(request)
        if response.isTruncated {
            throw KopfstimmeError.incomplete("Claude ist das Token-Budget ausgegangen, bevor die Antwort fertig war.")
        }
        return try Self.decodeJSON(response.text, as: type, stopReason: response.stopReason)
    }

    /// Billiger Ping (haiku, 1 Token) zum Prüfen des API-Keys.
    public func validateKey() async throws {
        let request = MessagesRequest(model: .haiku, maxTokens: 16, messages: [.user("Hallo")], effort: .low)
        _ = try await send(request)
    }

    // MARK: - Helfer (öffentlich für Tests und App)

    /// Baut den URLRequest für /v1/messages.
    public nonisolated func makeURLRequest(for request: MessagesRequest, stream: Bool) throws -> URLRequest {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw KopfstimmeError.missingCredentials }
        var base = baseURL.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + "/v1/messages") else { throw KopfstimmeError.invalidURL(base) }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 600
        urlRequest.setValue(key, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        if stream {
            urlRequest.setValue("text/event-stream", forHTTPHeaderField: "accept")
        }
        if request.usesRefusalFallback {
            urlRequest.setValue(Self.refusalFallbackBeta, forHTTPHeaderField: "anthropic-beta")
        }
        var body = request
        body.stream = stream
        urlRequest.httpBody = try JSONEncoder().encode(body)
        return urlRequest
    }

    /// Dekodiert eine Messages-Antwort; nur Blöcke vom Typ "text" fließen in `text` ein.
    public static func decodeResponse(_ data: Data) throws -> MessagesResponse {
        struct Raw: Decodable {
            let content: [JSONValue]
            let stopReason: String?
            let stopDetails: StopDetails?
            let usage: Usage?
            enum CodingKeys: String, CodingKey {
                case content
                case stopReason = "stop_reason"
                case stopDetails = "stop_details"
                case usage
            }
        }
        let raw: Raw
        do {
            raw = try JSONDecoder().decode(Raw.self, from: data)
        } catch {
            throw KopfstimmeError.decoding("Claude-Antwort: \(error.localizedDescription)")
        }
        let text = raw.content
            .filter { $0["type"]?.stringValue == "text" }
            .compactMap { $0["text"]?.stringValue }
            .joined()
        return MessagesResponse(text: text, stopReason: raw.stopReason, usage: raw.usage ?? Usage(),
                                content: raw.content,
                                stopDetails: raw.stopReason == StopReason.refusal ? raw.stopDetails : nil)
    }

    /// Fehler-JSON {"type":"error","error":{"type","message"}} → KopfstimmeError.
    public static func apiError(data: Data, status: Int) -> KopfstimmeError {
        struct Envelope: Decodable {
            struct Inner: Decodable { let type: String; let message: String }
            let error: Inner
        }
        if let envelope = try? JSONDecoder().decode(Envelope.self, from: data) {
            return .claude(type: envelope.error.type, message: envelope.error.message)
        }
        return .http(status: status, message: HTTP.bodySnippet(data))
    }

    /// Entfernt ```json … ```-Zäune und dekodiert den Text als `T`.
    public static func decodeJSON<T: Decodable>(_ text: String, as type: T.Type, stopReason: String? = nil) throws -> T {
        let cleaned = stripCodeFences(text)
        let decoder = JSONDecoder()
        do {
            return try decoder.decode(T.self, from: Data(cleaned.utf8))
        } catch let firstError {
            // Fallback: vom ersten { bzw. [ bis zur letzten } bzw. ].
            if let extracted = extractJSON(cleaned), extracted != cleaned,
               let value = try? decoder.decode(T.self, from: Data(extracted.utf8)) {
                return value
            }
            var message = "JSON passt nicht zum erwarteten Format (\(firstError.localizedDescription))"
            if stopReason == "max_tokens" {
                message += " – die Antwort wurde wegen max_tokens abgeschnitten"
            }
            throw KopfstimmeError.decoding(message)
        }
    }

    public static func stripCodeFences(_ text: String) -> String {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```") else { return trimmed }
        if let newline = trimmed.firstIndex(of: "\n") {
            trimmed = String(trimmed[trimmed.index(after: newline)...])
        } else {
            trimmed = String(trimmed.dropFirst(3))
        }
        trimmed = trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("```") {
            trimmed = String(trimmed.dropLast(3))
        }
        return trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func extractJSON(_ text: String) -> String? {
        guard let start = text.firstIndex(where: { $0 == "{" || $0 == "[" }) else { return nil }
        let closing: Character = text[start] == "{" ? "}" : "]"
        guard let end = text.lastIndex(of: closing), end > start else { return nil }
        return String(text[start...end])
    }
}
