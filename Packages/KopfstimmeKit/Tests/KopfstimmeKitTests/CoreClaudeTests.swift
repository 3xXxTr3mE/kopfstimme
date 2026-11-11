import Foundation
import Testing
@testable import KopfstimmeKit

@Suite("Core Claude")
struct CoreClaudeTests {
    // MARK: Request-Encoding

    @Test func encodesFullRequest() throws {
        let schema: JSONValue = ["type": "object", "properties": ["title": ["type": "string"]],
                                 "required": ["title"], "additionalProperties": false]
        let request = MessagesRequest(
            model: .sonnet,
            maxTokens: 4_000,
            system: [.text("Du bist Patricks Stimme.", cache: .ephemeral1h), .text("Zweiter Teil")],
            messages: [
                ChatMessage(role: .user, content: [
                    .text("Schau dir das an"),
                    .image(data: Data([0x01, 0x02, 0x03]), mediaType: "image/jpeg"),
                    .pdf(data: Data("PDF".utf8), title: "Datenblatt"),
                ]),
                .assistant("Okay"),
            ],
            tools: [.webFetch()],
            temperature: 0.7,
            jsonSchema: schema
        )
        let json = try CoreTestSupport.json(try JSONEncoder().encode(request))

        #expect(json["model"] as? String == "claude-sonnet-5-5")
        #expect(json["max_tokens"] as? Int == 4_000)
        #expect(json["temperature"] as? Double == 0.7)
        #expect(!json.keys.contains("stream"))

        let system = try #require(json["system"] as? [[String: Any]])
        #expect(system.count == 2)
        #expect(system[0]["type"] as? String == "text")
        #expect(system[0]["text"] as? String == "Du bist Patricks Stimme.")
        let cache = try #require(system[0]["cache_control"] as? [String: Any])
        #expect(cache["type"] as? String == "ephemeral")
        #expect(cache["ttl"] as? String == "1h")
        #expect(!system[1].keys.contains("cache_control"))

        let messages = try #require(json["messages"] as? [[String: Any]])
        #expect(messages.count == 2)
        #expect(messages[0]["role"] as? String == "user")
        #expect(messages[1]["role"] as? String == "assistant")
        let content = try #require(messages[0]["content"] as? [[String: Any]])
        #expect(content[0]["type"] as? String == "text")

        #expect(content[1]["type"] as? String == "image")
        let imageSource = try #require(content[1]["source"] as? [String: Any])
        #expect(imageSource["type"] as? String == "base64")
        #expect(imageSource["media_type"] as? String == "image/jpeg")
        #expect(imageSource["data"] as? String == "AQID")

        #expect(content[2]["type"] as? String == "document")
        #expect(content[2]["title"] as? String == "Datenblatt")
        let pdfSource = try #require(content[2]["source"] as? [String: Any])
        #expect(pdfSource["media_type"] as? String == "application/pdf")
        #expect(pdfSource["data"] as? String == Data("PDF".utf8).base64EncodedString())

        let tools = try #require(json["tools"] as? [[String: Any]])
        #expect(tools.count == 1)
        #expect(tools[0]["type"] as? String == "web_fetch_20260318")
        #expect(tools[0]["name"] as? String == "web_fetch")
        #expect(tools[0]["max_uses"] as? Int == 5)
        #expect(tools[0]["max_content_tokens"] as? Int == 20_000)

        let outputConfig = try #require(json["output_config"] as? [String: Any])
        let format = try #require(outputConfig["format"] as? [String: Any])
        #expect(format["type"] as? String == "json_schema")
        let encodedSchema = try #require(format["schema"] as? [String: Any])
        #expect(encodedSchema["type"] as? String == "object")
        #expect(encodedSchema["additionalProperties"] as? Bool == false)
    }

    @Test func omitsEmptyOptionalFields() throws {
        let request = MessagesRequest(model: .haiku, messages: [.user("Hi")])
        let json = try CoreTestSupport.json(try JSONEncoder().encode(request))
        #expect(Set(json.keys) == ["model", "max_tokens", "messages"])
        #expect(json["max_tokens"] as? Int == 8_000)
    }

    @Test func cacheControlEncoding() throws {
        let short = String(decoding: try JSONEncoder().encode(CacheControl.ephemeral5m), as: UTF8.self)
        #expect(short == #"{"type":"ephemeral"}"#)
        let json = try CoreTestSupport.json(try JSONEncoder().encode(CacheControl.ephemeral1h))
        #expect(json["ttl"] as? String == "1h")
    }

    @Test func urlRequestHeadersAndStreamFlag() throws {
        let client = ClaudeClient(apiKey: "sk-test", baseURL: URL(string: "https://example.test")!)
        let urlRequest = try client.makeURLRequest(for: MessagesRequest(model: .opus, messages: [.user("x")]), stream: true)
        #expect(urlRequest.url?.absoluteString == "https://example.test/v1/messages")
        #expect(urlRequest.httpMethod == "POST")
        #expect(urlRequest.value(forHTTPHeaderField: "x-api-key") == "sk-test")
        #expect(urlRequest.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        #expect(urlRequest.value(forHTTPHeaderField: "content-type") == "application/json")
        let json = try CoreTestSupport.json(try #require(urlRequest.httpBody))
        #expect(json["stream"] as? Bool == true)
        #expect(json["model"] as? String == "claude-opus-5-5")
    }

    @Test func missingKeyThrows() {
        let client = ClaudeClient(apiKey: "  ")
        #expect(throws: KopfstimmeError.missingCredentials) {
            _ = try client.makeURLRequest(for: MessagesRequest(model: .haiku, messages: [.user("x")]), stream: false)
        }
    }

    // MARK: Usage & Kosten

    @Test func usageDecodingWithMissingCacheFields() throws {
        let usage = try JSONDecoder().decode(Usage.self, from: Data(#"{"input_tokens":12,"output_tokens":34}"#.utf8))
        #expect(usage == Usage(inputTokens: 12, outputTokens: 34))
        let full = try JSONDecoder().decode(Usage.self, from: Data(
            #"{"input_tokens":1,"output_tokens":2,"cache_read_input_tokens":3,"cache_creation_input_tokens":4}"#.utf8))
        #expect(full == Usage(inputTokens: 1, outputTokens: 2, cacheReadInputTokens: 3, cacheCreationInputTokens: 4))
    }

    @Test func costCalculation() {
        let million = Usage(inputTokens: 1_000_000, outputTokens: 1_000_000)
        #expect(abs(million.estimatedCostUSD(model: .opus) - 24) < 1e-9)
        #expect(abs(million.estimatedCostUSD(model: .sonnet) - 12) < 1e-9)
        #expect(abs(million.estimatedCostUSD(model: .haiku) - 0.60) < 1e-9)

        let cached = Usage(inputTokens: 0, outputTokens: 0, cacheReadInputTokens: 1_000_000, cacheCreationInputTokens: 1_000_000)
        // sonnet: read 2 × 0.05 = 0.10, write 2 × 2 = 4
        #expect(abs(cached.estimatedCostUSD(model: .sonnet) - 4.10) < 1e-9)

        let small = Usage(inputTokens: 2_000, outputTokens: 500)
        // opus: 2000*4/1e6 + 500*20/1e6 = 0.008 + 0.01
        #expect(abs(small.estimatedCostUSD(model: .opus) - 0.018) < 1e-12)
    }

    @Test func modelDisplayNames() {
        #expect(ClaudeModel.allCases.count == 3)
        #expect(ClaudeModel.sonnet.displayName == "Claude Sonnet 5.5")
    }

    // MARK: SSE-Parser

    static let cannedStream = """
    event: message_start
    data: {"type":"message_start","message":{"id":"msg_1","type":"message","role":"assistant","content":[],"model":"claude-sonnet-5-5","stop_reason":null,"usage":{"input_tokens":25,"output_tokens":1,"cache_read_input_tokens":100,"cache_creation_input_tokens":0}}}

    event: content_block_start
    data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}

    event: ping
    data: {"type": "ping"}

    event: content_block_delta
    data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hallo"}}

    event: content_block_delta
    data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":" Welt"}}

    event: content_block_stop
    data: {"type":"content_block_stop","index":0}

    event: content_block_start
    data: {"type":"content_block_start","index":1,"content_block":{"type":"server_tool_use","id":"srvtoolu_1","name":"web_fetch","input":{}}}

    event: content_block_delta
    data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\\"url\\": \\"https://x.de\\"}"}}

    event: content_block_stop
    data: {"type":"content_block_stop","index":1}

    event: message_delta
    data: {"type":"message_delta","delta":{"stop_reason":"end_turn","stop_sequence":null},"usage":{"output_tokens":15}}

    event: message_stop
    data: {"type":"message_stop"}

    """

    @Test func parsesCannedStream() throws {
        let events = try ClaudeSSEParser.parse(Self.cannedStream)
        #expect(events == [
            .textDelta("Hallo"),
            .textDelta(" Welt"),
            .usage(Usage(inputTokens: 25, outputTokens: 15, cacheReadInputTokens: 100, cacheCreationInputTokens: 0)),
            .stop(reason: "end_turn"),
        ])
    }

    @Test func parserWorksWithoutBlankLinesAndCRLF() throws {
        var parser = ClaudeSSEParser()
        var events: [StreamEvent] = []
        let lines = Self.cannedStream.components(separatedBy: "\n").filter { !$0.isEmpty }.map { $0 + "\r" }
        for line in lines { events += try parser.consume(line: line) }
        events += parser.finish()
        #expect(events.count == 4)
        #expect(events.first == .textDelta("Hallo"))
    }

    @Test func parserEmitsUsageOnTruncatedStream() throws {
        let text = """
        data: {"type":"message_start","message":{"usage":{"input_tokens":3,"output_tokens":1}}}
        data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"A"}}
        data: {"type":"message_delta","delta":{"stop_reason":"max_tokens"},"usage":{"output_tokens":9}}
        """
        let events = try ClaudeSSEParser.parse(text)
        #expect(events == [.textDelta("A"), .usage(Usage(inputTokens: 3, outputTokens: 9)), .stop(reason: "max_tokens")])
    }

    @Test func parserThrowsOnErrorEvent() {
        let text = """
        event: error
        data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}
        """
        #expect(throws: KopfstimmeError.claude(type: "overloaded_error", message: "Overloaded")) {
            _ = try ClaudeSSEParser.parse(text)
        }
    }

    // MARK: Antwort-Dekodierung & JSON

    @Test func responseConcatenatesOnlyTextBlocks() throws {
        let body = """
        {"id":"msg_1","type":"message","role":"assistant","model":"claude-sonnet-5-5",
         "content":[
          {"type":"text","text":"Ich schaue mir das an. "},
          {"type":"server_tool_use","id":"srvtoolu_1","name":"web_fetch","input":{"url":"https://x.de"}},
          {"type":"web_fetch_tool_result","tool_use_id":"srvtoolu_1","content":{"type":"web_fetch_result","url":"https://x.de"}},
          {"type":"text","text":"Fertig."}
         ],
         "stop_reason":"end_turn","stop_sequence":null,
         "usage":{"input_tokens":10,"output_tokens":20,"cache_read_input_tokens":5}}
        """
        let response = try ClaudeClient.decodeResponse(Data(body.utf8))
        #expect(response.text == "Ich schaue mir das an. Fertig.")
        #expect(response.stopReason == "end_turn")
        #expect(response.usage == Usage(inputTokens: 10, outputTokens: 20, cacheReadInputTokens: 5))
    }

    struct Sample: Decodable, Sendable, Equatable {
        let title: String
        let count: Int
    }

    @Test func decodesJSONWithFences() throws {
        let fenced = "```json\n{\"title\":\"Hallo\",\"count\":2}\n```"
        #expect(try ClaudeClient.decodeJSON(fenced, as: Sample.self) == Sample(title: "Hallo", count: 2))
        let plain = "{\"title\":\"A\",\"count\":1}"
        #expect(try ClaudeClient.decodeJSON(plain, as: Sample.self) == Sample(title: "A", count: 1))
        let chatty = "Hier ist das JSON: {\"title\":\"B\",\"count\":3} – viel Spaß"
        #expect(try ClaudeClient.decodeJSON(chatty, as: Sample.self) == Sample(title: "B", count: 3))
        #expect(throws: KopfstimmeError.self) {
            _ = try ClaudeClient.decodeJSON("kein json", as: Sample.self)
        }
    }

    @Test func apiErrorMapping() {
        let body = Data(#"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#.utf8)
        #expect(ClaudeClient.apiError(data: body, status: 401) == .claude(type: "authentication_error", message: "invalid x-api-key"))
        #expect(ClaudeClient.apiError(data: Data("<html>Bad Gateway</html>".utf8), status: 502)
                == .http(status: 502, message: "<html>Bad Gateway</html>"))
    }

    // MARK: Netzwerk (Mock)

    @Test func sendAndSendJSONOverMock() async throws {
        let host = CoreTestSupport.uniqueHost("claude")
        let log = CoreRequestLog()
        CoreMockURLProtocol.register(host: host) { request, body in
            log.append(request, body)
            let reply = """
            {"content":[{"type":"text","text":"```json\\n{\\"title\\":\\"T\\",\\"count\\":7}\\n```"}],
             "stop_reason":"end_turn","usage":{"input_tokens":1,"output_tokens":2}}
            """
            return CoreMockURLProtocol.Reply(body: Data(reply.utf8))
        }
        let client = ClaudeClient(apiKey: "sk-abc", session: CoreTestSupport.session(),
                                  baseURL: URL(string: "https://\(host)")!)
        let request = MessagesRequest(model: .haiku, messages: [.user("Gib JSON")], jsonSchema: ["type": "object"])
        let sample = try await client.sendJSON(request, as: Sample.self)
        #expect(sample == Sample(title: "T", count: 7))

        let entry = try #require(log.entries.first)
        #expect(entry.request.url?.path == "/v1/messages")
        #expect(entry.request.value(forHTTPHeaderField: "x-api-key") == "sk-abc")
        #expect(entry.request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        let json = try CoreTestSupport.json(entry.body)
        #expect(json.keys.contains("output_config"))
        #expect(!json.keys.contains("stream"))
    }

    @Test func sendMapsAPIError() async throws {
        let host = CoreTestSupport.uniqueHost("claude")
        CoreMockURLProtocol.register(host: host) { _, _ in
            CoreMockURLProtocol.Reply(status: 529, body: Data(#"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#.utf8))
        }
        let client = ClaudeClient(apiKey: "sk", session: CoreTestSupport.session(), baseURL: URL(string: "https://\(host)")!)
        await #expect(throws: KopfstimmeError.claude(type: "overloaded_error", message: "Overloaded")) {
            try await client.validateKey()
        }
    }

    @Test func streamOverMock() async throws {
        let host = CoreTestSupport.uniqueHost("claude")
        let log = CoreRequestLog()
        let canned = Self.cannedStream
        CoreMockURLProtocol.register(host: host) { request, body in
            log.append(request, body)
            return CoreMockURLProtocol.Reply(headers: ["Content-Type": "text/event-stream"], body: Data(canned.utf8))
        }
        let client = ClaudeClient(apiKey: "sk", session: CoreTestSupport.session(), baseURL: URL(string: "https://\(host)")!)
        var events: [StreamEvent] = []
        for try await event in client.stream(MessagesRequest(model: .sonnet, messages: [.user("Schreib")])) {
            events.append(event)
        }
        #expect(events.count == 4)
        #expect(events.last == .stop(reason: "end_turn"))
        let text = events.compactMap { event -> String? in
            if case .textDelta(let delta) = event { return delta }
            return nil
        }.joined()
        #expect(text == "Hallo Welt")
        let json = try CoreTestSupport.json(try #require(log.entries.first).body)
        #expect(json["stream"] as? Bool == true)
    }

    // MARK: Kosten-Hauptbuch

    @Test func ledgerAccumulatesSendAndStreamAndResets() async throws {
        let sendHost = CoreTestSupport.uniqueHost("claude-ledger-send")
        CoreMockURLProtocol.register(host: sendHost) { _, _ in
            let reply = """
            {"content":[{"type":"text","text":"{\\"title\\":\\"T\\",\\"count\\":1}"}],
             "stop_reason":"end_turn","usage":{"input_tokens":1000,"output_tokens":200,"cache_read_input_tokens":50}}
            """
            return CoreMockURLProtocol.Reply(body: Data(reply.utf8))
        }
        let session = CoreTestSupport.session()
        let client = ClaudeClient(apiKey: "sk", session: session, baseURL: URL(string: "https://\(sendHost)")!)
        #expect(await client.totalUsage == Usage())
        #expect(await client.totalCostUSD == 0)

        let perCall = Usage(inputTokens: 1000, outputTokens: 200, cacheReadInputTokens: 50)
        _ = try await client.send(MessagesRequest(model: .haiku, messages: [.user("a")]))
        _ = try await client.sendJSON(MessagesRequest(model: .opus, messages: [.user("b")]), as: Sample.self)
        let afterSend = perCall + perCall
        let sendCost = perCall.estimatedCostUSD(model: .haiku) + perCall.estimatedCostUSD(model: .opus)
        #expect(await client.totalUsage == afterSend)
        let sendTotal = await client.totalCostUSD
        #expect(abs(sendTotal - sendCost) < 1e-12)

        await client.resetLedger()
        #expect(await client.totalUsage == Usage())
        #expect(await client.totalCostUSD == 0)

        let streamHost = CoreTestSupport.uniqueHost("claude-ledger-stream")
        let canned = Self.cannedStream
        CoreMockURLProtocol.register(host: streamHost) { _, _ in
            CoreMockURLProtocol.Reply(headers: ["Content-Type": "text/event-stream"], body: Data(canned.utf8))
        }
        let streamClient = ClaudeClient(apiKey: "sk", session: session, baseURL: URL(string: "https://\(streamHost)")!)
        for try await _ in streamClient.stream(MessagesRequest(model: .sonnet, messages: [.user("Schreib")])) {}
        let streamUsage = Usage(inputTokens: 25, outputTokens: 15, cacheReadInputTokens: 100, cacheCreationInputTokens: 0)
        #expect(await streamClient.totalUsage == streamUsage)
        let streamTotal = await streamClient.totalCostUSD
        #expect(abs(streamTotal - streamUsage.estimatedCostUSD(model: .sonnet)) < 1e-12)

        // Zweiter Stream summiert weiter.
        for try await _ in streamClient.stream(MessagesRequest(model: .sonnet, messages: [.user("Nochmal")])) {}
        #expect(await streamClient.totalUsage == streamUsage + streamUsage)

        await streamClient.resetLedger()
        #expect(await streamClient.totalUsage == Usage())
        #expect(await streamClient.totalCostUSD == 0)
    }

    @Test func streamSurfacesHTTPError() async throws {
        let host = CoreTestSupport.uniqueHost("claude")
        CoreMockURLProtocol.register(host: host) { _, _ in
            CoreMockURLProtocol.Reply(status: 401, body: Data(#"{"type":"error","error":{"type":"authentication_error","message":"invalid"}}"#.utf8))
        }
        let client = ClaudeClient(apiKey: "sk", session: CoreTestSupport.session(), baseURL: URL(string: "https://\(host)")!)
        await #expect(throws: KopfstimmeError.claude(type: "authentication_error", message: "invalid")) {
            for try await _ in client.stream(MessagesRequest(model: .sonnet, messages: [.user("x")])) {}
        }
    }
}
