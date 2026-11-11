import Foundation

/// Gemeinsame Netzwerk-Helfer.
enum HTTP {
    static func perform(_ request: URLRequest, session: URLSession) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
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
