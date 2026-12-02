import Foundation
import KopfstimmeKit

/// Lokaler Cache der WordPress-Posts und Kategorien (JSON in Application Support, nicht in SwiftData).
actor CorpusStore {
    struct Snapshot: Codable, Sendable {
        var posts: [WPPost]
        var categories: [WPTerm]
        var updatedAt: Date
    }

    private let directory: URL
    private let fileURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        directory = base.appending(path: "Kopfstimme", directoryHint: .isDirectory)
        fileURL = directory.appending(path: "corpus.json", directoryHint: .notDirectory)
    }

    func load() -> Snapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    func save(_ snapshot: Snapshot) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
    }

    func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// Löscht den Cache sofort (ohne Actor-Hop), z. B. beim Trennen von WordPress.
    nonisolated static func clearSynchronously() {
        try? FileManager.default.removeItem(at: CorpusStore().fileURL)
    }
}
