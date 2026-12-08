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

    /// Anlass der Tipp-Fassungen – die räumt das Kürzen zuerst weg.
    nonisolated static let typingLabel = "Beim Schreiben"

    /// Geladene Verläufe (älteste zuerst).
    private var cache: [UUID: [DraftVersion]] = [:]
    /// Entwürfe, deren Datei sich nicht lesen ließ: Hier wird nichts geschrieben, sonst wäre der alte Verlauf weg.
    @ObservationIgnored private var unwritable: Set<UUID> = []
    /// Letzter Schreib-/Löschvorgang – jeder neue wartet auf den vorigen, damit die Reihenfolge stimmt.
    @ObservationIgnored private var lastWrite: Task<Void, Never>?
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
        list = Self.trimmed(list, limit: Self.limit)
        cache[draftID] = list
        save(list, for: draftID)
    }

    /// Beim Tippen: höchstens alle `typingInterval` und nur bei spürbarer Änderung gegenüber der neuesten Fassung.
    func recordTyping(_ markdown: String, for draftID: UUID, at date: Date = .now) {
        let list = loaded(draftID)
        guard let last = list.last else {
            record(markdown, for: draftID, kind: .own, label: Self.typingLabel, at: date)
            return
        }
        guard date.timeIntervalSince(last.date) >= Self.typingInterval, last.markdown != markdown else { return }
        // Günstige Schätzung statt Diff (läuft auf dem Main-Actor bei jeder Tipp-Pause).
        guard Self.changedWordEstimate(last.markdown, markdown) >= Self.typingMinimumChangedWords else { return }
        record(markdown, for: draftID, kind: .own, label: Self.typingLabel, at: date)
    }

    /// Unterschied der Wort-Häufigkeiten (Summe |a − b| je Wort): O(n), erfasst Einfügen, Löschen und Ersetzen.
    /// Umstellen ohne neue Wörter zählt nicht – für die Schwelle „spürbar geändert“ reicht das.
    nonisolated static func changedWordEstimate(_ old: String, _ new: String) -> Int {
        func bag(_ text: String) -> [Substring: Int] {
            var counts: [Substring: Int] = [:]
            for word in text.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation }) { counts[word, default: 0] += 1 }
            return counts
        }
        let a = bag(old), b = bag(new)
        var total = 0
        for (word, count) in a { total += abs(count - (b[word] ?? 0)) }
        for (word, count) in b where a[word] == nil { total += count }
        return total
    }

    /// Kürzt auf `limit`: zuerst die ältesten Tipp-Fassungen, KI-Fassungen und „Vor …“-Sicherungen erst,
    /// wenn sonst nichts mehr geht. Die neueste Fassung bleibt immer.
    nonisolated static func trimmed(_ list: [DraftVersion], limit: Int) -> [DraftVersion] {
        guard list.count > limit else { return list }
        var result = list
        var excess = result.count - limit
        var index = 0
        while excess > 0, index < result.count - 1 {
            if result[index].kind == .own, result[index].label == typingLabel {
                result.remove(at: index)
                excess -= 1
            } else {
                index += 1
            }
        }
        if excess > 0 { result.removeFirst(excess) }
        return result
    }

    // MARK: Aufräumen

    func remove(draftID: UUID) {
        cache[draftID] = nil
        unwritable.remove(draftID)
        guard persists else { return }
        let url = fileURL(draftID)
        enqueue { try? FileManager.default.removeItem(at: url) }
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
        if persists {
            let url = fileURL(draftID)
            switch Self.read(url) {
            case .missing:
                break
            case .intact(let versions):
                list = versions
            case .damaged(let recovered):
                // Was sich retten ließ, bleibt; das Original wandert beiseite statt überschrieben zu werden.
                list = recovered
                if !Self.moveAside(url) { unwritable.insert(draftID) }
            case .unreadable:
                unwritable.insert(draftID)
            }
        }
        cache[draftID] = list
        return list
    }

    enum ReadResult: Equatable {
        case missing, intact([DraftVersion]), damaged([DraftVersion]), unreadable
    }

    /// Liest einen Verlauf; einzelne kaputte Einträge fallen weg (lossy), statt alles zu verwerfen.
    nonisolated static func read(_ url: URL) -> ReadResult {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return .missing }
        guard let data = try? Data(contentsOf: url) else { return .unreadable }
        return decode(data)
    }

    nonisolated static func decode(_ data: Data) -> ReadResult {
        struct Lossy: Decodable {
            let value: DraftVersion?
            init(from decoder: any Decoder) throws { value = try? DraftVersion(from: decoder) }
        }
        guard let items = try? JSONDecoder().decode([Lossy].self, from: data) else { return .damaged([]) }
        let decoded = items.compactMap(\.value)
        // Doppelte IDs (alte/kaputte Datei) würden Listen in SwiftUI durcheinanderbringen – erste gewinnt.
        var seen = Set<UUID>()
        let versions = decoded.filter { seen.insert($0.id).inserted }
        return decoded.count == items.count ? .intact(versions) : .damaged(versions)
    }

    /// Benennt eine beschädigte Datei in `<id>.corrupt-<Zeitstempel>.json` um. `false`, wenn das scheitert.
    nonisolated static func moveAside(_ url: URL, now: Date = .now) -> Bool {
        let stem = url.deletingPathExtension().lastPathComponent
        let target = url.deletingLastPathComponent()
            .appending(path: "\(stem).corrupt-\(Int(now.timeIntervalSince1970)).json")
        return (try? FileManager.default.moveItem(at: url, to: target)) != nil
    }

    private func save(_ list: [DraftVersion], for draftID: UUID) {
        guard persists, !unwritable.contains(draftID) else { return }
        let directory = directory
        let url = fileURL(draftID)
        enqueue {
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let data = try JSONEncoder().encode(list)
                try data.write(to: url, options: .atomic)
            } catch {
                // Verlauf ist ein Sicherheitsnetz – ein Schreibfehler darf das Schreiben nicht stören.
            }
        }
    }

    /// Datei-Arbeit im Hintergrund, streng nacheinander.
    private func enqueue(_ work: @escaping @Sendable () -> Void) {
        let previous = lastWrite
        lastWrite = Task.detached(priority: .utility) {
            await previous?.value
            work()
        }
    }

    /// Tests: wartet, bis alle Datei-Arbeiten erledigt sind.
    func flush() async { await lastWrite?.value }

    private func fileURL(_ draftID: UUID) -> URL {
        directory.appending(path: "\(draftID.uuidString).json")
    }
}
