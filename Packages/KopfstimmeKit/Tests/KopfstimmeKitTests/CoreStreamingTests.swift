import Foundation
import Testing
@testable import KopfstimmeKit
import Synchronization

private func streamClient(host: String, maxRetries: Int = 2) -> ClaudeClient {
    ClaudeClient(apiKey: "sk", session: CoreTestSupport.session(), baseURL: URL(string: "https://\(host)")!,
                 maxRetries: maxRetries, retryBaseDelay: .milliseconds(1))
}

private func sse(_ text: String) -> CoreMockURLProtocol.Reply {
    CoreMockURLProtocol.Reply(headers: ["Content-Type": "text/event-stream"], body: Data(text.utf8))
}

/// Sammelt Events bis zum Ende bzw. bis zum Fehler.
private func collect(_ stream: AsyncThrowingStream<StreamEvent, Error>) async -> (events: [StreamEvent], error: (any Error)?) {
    var events: [StreamEvent] = []
    do {
        for try await event in stream { events.append(event) }
        return (events, nil)
    } catch {
        return (events, error)
    }
}

@Suite("Core Claude – Streaming")
struct CoreStreamingTests {

    @Test func parserBillsStartUsageImmediatelyThenOnlyDelta() throws {
        var parser = ClaudeSSEParser()
        _ = try parser.consume(line: #"data: {"type":"message_start","message":{"usage":{"input_tokens":25,"output_tokens":1,"cache_read_input_tokens":100}}}"#)
        #expect(parser.takeUnbilledUsage() == Usage(inputTokens: 25, outputTokens: 1, cacheReadInputTokens: 100))
        #expect(parser.takeUnbilledUsage() == Usage())
        _ = try parser.consume(line: #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":15}}"#)
        #expect(parser.takeUnbilledUsage() == Usage(outputTokens: 14))
        let final = try parser.consume(line: #"data: {"type":"message_stop"}"#)
        // Das Event trägt weiterhin die Gesamtsumme.
        #expect(final.first == .usage(Usage(inputTokens: 25, outputTokens: 15, cacheReadInputTokens: 100)))
        #expect(parser.takeUnbilledUsage() == Usage())
    }

    @Test func completeStreamIsBilledExactlyOnce() async throws {
        let host = CoreTestSupport.uniqueHost("stream-ledger")
        CoreMockURLProtocol.register(host: host) { _, _ in
            sse("""
            data: {"type":"message_start","message":{"usage":{"input_tokens":1000,"output_tokens":1}}}
            data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hallo"}}
            data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":200}}
            data: {"type":"message_stop"}

            """)
        }
        let client = streamClient(host: host)
        let result = await collect(client.stream(MessagesRequest(model: .sonnet, messages: [.user("Hi")])))
        #expect(result.error == nil)
        #expect(result.events.contains(.usage(Usage(inputTokens: 1000, outputTokens: 200))))
        #expect(await client.totalUsage == Usage(inputTokens: 1000, outputTokens: 200))
    }

    @Test func abortedStreamIsStillBilled() async throws {
        let host = CoreTestSupport.uniqueHost("stream-abort")
        CoreMockURLProtocol.register(host: host) { _, _ in
            // Kein message_delta, kein message_stop: Verbindung reißt mitten in der Antwort ab.
            sse("""
            data: {"type":"message_start","message":{"usage":{"input_tokens":5000,"output_tokens":1}}}
            data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Anf"}}

            """)
        }
        let client = streamClient(host: host)
        let result = await collect(client.stream(MessagesRequest(model: .opus, messages: [.user("Hi")])))
        #expect(result.events == [.textDelta("Anf")])
        guard case .incomplete? = result.error as? KopfstimmeError else {
            Issue.record("`.incomplete` erwartet, bekommen: \(String(describing: result.error))")
            return
        }
        #expect(await client.totalUsage == Usage(inputTokens: 5000, outputTokens: 1))
        #expect(await client.totalCostUSD > 0)
    }

    @Test func streamRetriesNetworkErrorBeforeFirstByte() async throws {
        let host = CoreTestSupport.uniqueHost("stream-retry")
        let counter = Mutex(0)
        CoreMockURLProtocol.register(host: host) { _, _ in
            let n = counter.withLock { value -> Int in value += 1; return value }
            if n == 1 { throw URLError(.networkConnectionLost) }
            return sse("""
            data: {"type":"message_start","message":{"usage":{"input_tokens":3,"output_tokens":1}}}
            data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"ok"}}
            data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":2}}
            data: {"type":"message_stop"}

            """)
        }
        let client = streamClient(host: host)
        let result = await collect(client.stream(MessagesRequest(model: .haiku, messages: [.user("Hi")])))
        #expect(result.error == nil)
        #expect(result.events.first == .textDelta("ok"))
        #expect(counter.withLock { $0 } == 2)
    }

    @Test func streamGivesUpAfterMaxRetries() async throws {
        let host = CoreTestSupport.uniqueHost("stream-retry-fail")
        let counter = Mutex(0)
        CoreMockURLProtocol.register(host: host) { _, _ in
            counter.withLock { $0 += 1 }
            throw URLError(.timedOut)
        }
        let client = streamClient(host: host, maxRetries: 1)
        let result = await collect(client.stream(MessagesRequest(model: .haiku, messages: [.user("Hi")])))
        #expect(result.error != nil)
        #expect(counter.withLock { $0 } == 2)
    }

    @Test func streamDoesNotRetryNonTransientNetworkError() async throws {
        let host = CoreTestSupport.uniqueHost("stream-no-retry")
        let counter = Mutex(0)
        CoreMockURLProtocol.register(host: host) { _, _ in
            counter.withLock { $0 += 1 }
            throw URLError(.badURL)
        }
        let client = streamClient(host: host)
        let result = await collect(client.stream(MessagesRequest(model: .haiku, messages: [.user("Hi")])))
        #expect(result.error != nil)
        #expect(counter.withLock { $0 } == 1)
    }

    /// Ablehnung mitten im Stream: Der Aufrufer bekommt den bisherigen Text, dann `.stop(reason: "refusal")`
    /// und zum Schluss eindeutig `KopfstimmeError.refusal` – nie ein normales Ende.
    @Test func refusalAfterTextIsDistinguishable() async throws {
        let host = CoreTestSupport.uniqueHost("stream-refusal")
        CoreMockURLProtocol.register(host: host) { _, _ in
            sse("""
            data: {"type":"message_start","message":{"usage":{"input_tokens":3,"output_tokens":1}}}
            data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Teil"}}
            data: {"type":"message_delta","delta":{"stop_reason":"refusal","stop_details":{"type":"refusal","category":"x","explanation":"Nein."}},"usage":{"output_tokens":2}}
            data: {"type":"message_stop"}

            """)
        }
        let client = streamClient(host: host)
        let result = await collect(client.stream(MessagesRequest(model: .sonnet, messages: [.user("Hi")])))
        #expect(result.events == [.textDelta("Teil"), .usage(Usage(inputTokens: 3, outputTokens: 2)),
                                  .stop(reason: "refusal")])
        #expect(result.error as? KopfstimmeError == .refusal(category: "x", explanation: "Nein."))
        #expect(await client.totalUsage == Usage(inputTokens: 3, outputTokens: 2))
    }
}
