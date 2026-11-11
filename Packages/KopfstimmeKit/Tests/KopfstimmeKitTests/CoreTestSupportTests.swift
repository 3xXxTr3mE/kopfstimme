import Foundation
import Testing
@testable import KopfstimmeKit

/// URLProtocol-Mock: Handler werden pro Host registriert, damit parallel laufende Tests sich nicht stören.
final class CoreMockURLProtocol: URLProtocol, @unchecked Sendable {
    struct Reply: Sendable {
        var status: Int = 200
        var headers: [String: String] = ["Content-Type": "application/json"]
        var body: Data = Data()
    }

    typealias Handler = @Sendable (URLRequest, Data) throws -> Reply

    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]

    static func register(host: String, handler: @escaping Handler) {
        lock.lock()
        handlers[host] = handler
        lock.unlock()
    }

    static func handler(for host: String) -> Handler? {
        lock.lock()
        defer { lock.unlock() }
        return handlers[host]
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let request = self.request
        guard let url = request.url, let host = url.host, let handler = Self.handler(for: host) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        do {
            let reply = try handler(request, Self.body(of: request))
            guard let response = HTTPURLResponse(url: url, statusCode: reply.status,
                                                 httpVersion: "HTTP/1.1", headerFields: reply.headers) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: reply.body)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

/// Protokolliert Anfragen threadsicher für spätere Prüfungen.
final class CoreRequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [(request: URLRequest, body: Data)] = []

    func append(_ request: URLRequest, _ body: Data) {
        lock.lock()
        storage.append((request, body))
        lock.unlock()
    }

    var entries: [(request: URLRequest, body: Data)] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

enum CoreTestSupport {
    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CoreMockURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    static func uniqueHost(_ prefix: String) -> String {
        "\(prefix)-\(UUID().uuidString.lowercased()).test"
    }

    static func json(_ data: Data) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: data)
        guard let dict = object as? [String: Any] else {
            throw KopfstimmeError.decoding("kein JSON-Objekt")
        }
        return dict
    }

    static func query(_ url: URL?) -> [String: String] {
        guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return [:] }
        var result: [String: String] = [:]
        for item in components.queryItems ?? [] { result[item.name] = item.value ?? "" }
        return result
    }
}

@Suite("Core Test-Infrastruktur")
struct CoreTestSupportTests {
    @Test func mockRoutesByHost() async throws {
        let host = CoreTestSupport.uniqueHost("mock")
        CoreMockURLProtocol.register(host: host) { _, _ in
            CoreMockURLProtocol.Reply(status: 201, body: Data("ok".utf8))
        }
        let url = try #require(URL(string: "https://\(host)/x"))
        let (data, response) = try await CoreTestSupport.session().data(from: url)
        #expect(String(decoding: data, as: UTF8.self) == "ok")
        #expect((response as? HTTPURLResponse)?.statusCode == 201)
    }
}
