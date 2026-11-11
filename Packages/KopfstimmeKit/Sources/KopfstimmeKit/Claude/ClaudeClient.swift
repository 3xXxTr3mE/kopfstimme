import Foundation

public actor ClaudeClient {
    let apiKey: String
    let session: URLSession
    let baseURL: URL

    /// Laufendes Kosten-Hauptbuch über alle Aufrufe dieses Clients (send, sendJSON, stream).
    public private(set) var totalUsage: Usage = Usage()
    public private(set) var totalCostUSD: Double = 0

    public init(apiKey: String, session: URLSession = .shared,
                baseURL: URL = URL(string: "https://api.anthropic.com")!) {
        self.apiKey = apiKey
        self.session = session
        self.baseURL = baseURL
    }

    public func send(_ request: MessagesRequest) async throws -> MessagesResponse {
        let urlRequest = try makeURLRequest(for: request, stream: false)
        let (data, http) = try await HTTP.perform(urlRequest, session: session)
        guard (200..<300).contains(http.statusCode) else {
            throw Self.apiError(data: data, status: http.statusCode)
        }
        let response = try Self.decodeResponse(data)
        record(response.usage, model: request.model)
        return response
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
        let built: Result<URLRequest, any Error> = Result { try self.makeURLRequest(for: request, stream: true) }
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let urlRequest = try built.get()
                    let (bytes, response) = try await session.bytes(for: urlRequest)
                    guard let http = response as? HTTPURLResponse else {
                        throw KopfstimmeError.http(status: 0, message: "Keine HTTP-Antwort")
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        var body = Data()
                        for try await byte in bytes { body.append(byte) }
                        throw ClaudeClient.apiError(data: body, status: http.statusCode)
                    }
                    var parser = ClaudeSSEParser()
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        for event in try parser.consume(line: line) {
                            if case .usage(let usage) = event { await self.record(usage, model: model) }
                            continuation.yield(event)
                        }
                    }
                    for event in parser.finish() {
                        if case .usage(let usage) = event { await self.record(usage, model: model) }
                        continuation.yield(event)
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
        return try Self.decodeJSON(response.text, as: type, stopReason: response.stopReason)
    }

    /// Billiger Ping (haiku, 1 Token) zum Prüfen des API-Keys.
    public func validateKey() async throws {
        let request = MessagesRequest(model: .haiku, maxTokens: 1, messages: [.user("Hallo")])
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
        var body = request
        body.stream = stream
        urlRequest.httpBody = try JSONEncoder().encode(body)
        return urlRequest
    }

    /// Dekodiert eine Messages-Antwort; nur Blöcke vom Typ "text" fließen in `text` ein.
    public static func decodeResponse(_ data: Data) throws -> MessagesResponse {
        struct Block: Decodable {
            let type: String
            let text: String?
        }
        struct Raw: Decodable {
            let content: [Block]
            let stopReason: String?
            let usage: Usage?
            enum CodingKeys: String, CodingKey {
                case content
                case stopReason = "stop_reason"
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
            .filter { $0.type == "text" }
            .compactMap(\.text)
            .joined()
        return MessagesResponse(text: text, stopReason: raw.stopReason, usage: raw.usage ?? Usage())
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
