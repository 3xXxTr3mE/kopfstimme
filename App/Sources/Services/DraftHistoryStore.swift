import Foundation
import Observation
import KopfstimmeKit

/// Eine gesicherte Fassung des Textes.
struct DraftVersion: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// Fassung, die Claude geschrieben oder überarbeitet hat.
        case ai
        /// Dein Stand – vor einer KI-Aktion, beim Tippen oder vor dem Wiederherstellen.
        case own
    }

    var id = UUID()
    var date: Date
    var kind: Kind
    /// Anlass, fertig zum Anzeigen („Vor dem Stil-Check“).
    var label: String
    var markdown: String
    var wordCount: Int

    var symbol: String {
        switch kind {
        case .ai: "sparkles"
        case .own: "person.crop.circle"
        }
    }
}

/// Versionsverlauf je Entwurf – nur lokal auf diesem Gerät (`Application Support/History/<id>.json`),
/// bewusst ohne SwiftData/CloudKit-Feld: kein Schema-Deploy, kein Sync-Ballast.
///
/// Gesichert wird automatisch vor und nach jeder KI-Aktion, die den Text ersetzt, vor dem Wiederherstellen und
/// beim Tippen höchstens alle `typingInterval` bei spürbarer Änderung. Je Entwurf höchstens `limit` Fassungen;
/// eine Fassung gleich der neuesten wird nicht doppelt gespeichert.
@Observable @MainActor
final class DraftHistoryStore {
    static let shared = DraftHistoryStore()

    static let limit = 50
    static let typingInterval: TimeInterval = 10 * 60
    /// So viele Wörter müssen sich seit der letzten Fassung geändert haben, damit Tippen eine neue auslöst.
    static let typingMinimumChangedWords = 15

    /// Geladene Verläufe (älteste zuerst).
    private var cache: [UUID: [DraftVersion]] = [:]
    /// Demo/Tests: nichts auf die Platte schreiben.
    @ObservationIgnored private let persists: Bool
    @ObservationIgnored private let directory: URL

    init(directory: URL? = nil, persists: Bool = !DemoData.isActive) {
        self.persists = persists
        self.directory = directory ?? URL.applicationSupportDirectory.appending(path: "History", directoryHint: .isDirectory)
    }

    // MARK: Lesen

    /// Neueste zuerst.
    func versions(for draftID: UUID) -> [DraftVersion] {
        loaded(draftID).reversed()
    }

    func hasVersions(for draftID: UUID) -> Bool { !loaded(draftID).isEmpty }

    // MARK: Sichern

    /// Sichert `markdown` als neue Fassung, außer sie ist leer oder gleich der neuesten.
    func record(_ markdown: String, for draftID: UUID, kind: DraftVersion.Kind, label: String, at date: Date = .now) {
        guard markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else { return }
        var list = loaded(draftID)
        if list.last?.markdown == markdown { return }
        list.append(DraftVersion(date: date, kind: kind, label: label, markdown: markdown,
                                 wordCount: PublishCheck.wordCount(markdown)))
        if list.count > Self.limit { list.removeFirst(list.count - Self.limit) }
        cache[draftID] = list
        save(list, for: draftID)
    }

    /// Beim Tippen: höchstens alle `typingInterval` und nur bei spürbarer Änderung gegenüber der neuesten Fassung.
    func recordTyping(_ markdown: String, for draftID: UUID, at date: Date = .now) {
        let list = loaded(draftID)
        guard let last = list.last else {
            record(markdown, for: draftID, kind: .own, label: "Beim Schreiben", at: date)
            return
        }
        guard date.timeIntervalSince(last.date) >= Self.typingInterval, last.markdown != markdown else { return }
        let summary = TextDiff.summary(of: TextDiff.diff(from: last.markdown, to: markdown))
        guard summary.insertedWords + summary.removedWords >= Self.typingMinimumChangedWords else { return }
        record(markdown, for: draftID, kind: .own, label: "Beim Schreiben", at: date)
    }

    // MARK: Aufräumen

    func remove(draftID: UUID) {
        cache[draftID] = nil
        guard persists else { return }
        try? FileManager.default.removeItem(at: fileURL(draftID))
    }

    /// Entfernt Verläufe gelöschter Entwürfe (auch per iCloud auf anderen Geräten gelöscht). Vorsichtig:
    /// nur Dateien, die seit `minimumAge` unverändert sind, und nie, wenn gar keine Entwürfe bekannt sind
    /// (iCloud noch nicht geladen oder Ersatzspeicher).
    func pruneOrphans(existing: Set<UUID>, minimumAge: TimeInterval = 30 * 86_400, now: Date = .now) {
        guard persists, !existing.isEmpty else { return }
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)
        else { return }
        for file in files where file.pathExtension == "json" {
            guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent), !existing.contains(id) else { continue }
            let modified = (try? file.resourceValues(forKeys: Set(keys)))?.contentModificationDate ?? now
            if now.timeIntervalSince(modified) >= minimumAge {
                try? FileManager.default.removeItem(at: file)
                cache[id] = nil
            }
        }
    }

    // MARK: Demo

    /// Beispielverlauf für den Demo-Entwurf (nur im Speicher; Demo-Modus gibt es nur in Debug-Builds).
    func seedDemo(for draftID: UUID, current: String) {
        let paragraphs = current.components(separatedBy: "\n\n")
        let firstDraft = paragraphs.prefix(5).joined(separator: "\n\n")
            .replacingOccurrences(of: "langsame Sehen", with: "genaue Hinsehen")
        let critiqued = paragraphs.dropLast(3).joined(separator: "\n\n")
        let now = Date.now
        cache[draftID] = [
            DraftVersion(date: now.addingTimeInterval(-3 * 86_400), kind: .ai, label: "Claude hat geschrieben",
                         markdown: firstDraft, wordCount: PublishCheck.wordCount(firstDraft)),
            DraftVersion(date: now.addingTimeInterval(-3 * 86_400 + 600), kind: .ai, label: "Nach dem Stil-Check",
                         markdown: critiqued, wordCount: PublishCheck.wordCount(critiqued)),
            DraftVersion(date: now.addingTimeInterval(-26 * 3_600), kind: .own, label: "Beim Schreiben",
                         markdown: current, wordCount: PublishCheck.wordCount(current))
        ]
    }

    // MARK: Datei

    private func loaded(_ draftID: UUID) -> [DraftVersion] {
        if let cached = cache[draftID] { return cached }
        var list: [DraftVersion] = []
        if persists, let data = try? Data(contentsOf: fileURL(draftID)),
           let decoded = try? JSONDecoder().decode([DraftVersion].self, from: data) {
            list = decoded
        }
        cache[draftID] = list
        return list
    }

    private func save(_ list: [DraftVersion], for draftID: UUID) {
        guard persists else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(list)
            try data.write(to: fileURL(draftID), options: .atomic)
        } catch {
            // Verlauf ist ein Sicherheitsnetz – ein Schreibfehler darf das Schreiben nicht stören.
        }
    }

    private func fileURL(_ draftID: UUID) -> URL {
        directory.appending(path: "\(draftID.uuidString).json")
    }
}
