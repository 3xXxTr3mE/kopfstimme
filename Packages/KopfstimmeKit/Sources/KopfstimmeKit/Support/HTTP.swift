import Foundation

/// Gemeinsame Netzwerk-Helfer.
enum HTTP {
    static func perform(_ request: URLRequest, session: URLSession,
                        delegate: (any URLSessionTaskDelegate)? = nil) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request, delegate: delegate)
            guard let http = response as? HTTPURLResponse else {
                throw KopfstimmeError.http(status: 0, message: "Keine HTTP-Antwort")
            }
            return (data, http)
        } catch {
            throw mapError(error)
        }
    }

    /// Übersetzt Abbrüche in `KopfstimmeError.cancelled`, alles andere bleibt.
    static func mapError(_ error: any Error) -> any Error {
        if error is CancellationError { return KopfstimmeError.cancelled }
        if let urlError = error as? URLError, urlError.code == .cancelled { return KopfstimmeError.cancelled }
        return error
    }

    static func bodySnippet(_ data: Data, limit: Int = 300) -> String {
        let text = String(decoding: data.prefix(limit * 4), as: UTF8.self)
        return String(text.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Folgt Weiterleitungen nur innerhalb derselben Website und nur über https.
/// Sonst landete das WordPress-Anwendungspasswort (Basic-Auth) samt POST-Inhalt bei einer fremden Domain.
/// Abgelehnte Weiterleitungen liefern die 3xx-Antwort zurück – der Aufrufer meldet sie als Fehler.
final class SameSiteRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    let origin: URL

    init(origin: URL) { self.origin = origin }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        Self.allows(from: origin, to: request.url) ? request : nil
    }

    static func allows(from origin: URL, to target: URL?) -> Bool {
        guard let target, target.scheme?.lowercased() == "https" else { return false }
        return WordPressAuth.sameSite(origin, target)
    }
}
