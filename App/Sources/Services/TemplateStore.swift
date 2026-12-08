import Foundation
import Observation
import KopfstimmeKit

/// Briefing-Vorlagen: mitgelieferte plus eigene. Eigene liegen nur lokal als JSON in Application Support
/// (bewusst kein neues CloudKit-Feld und keine neue Entitlement) – je Gerät.
@Observable @MainActor
final class TemplateStore {
    static let shared = TemplateStore()

    /// Eigene Vorlagen in deiner Reihenfolge.
    private(set) var customTemplates: [BriefingTemplate] = []
    /// Letzter Speicherfehler (für einen Hinweis in der Verwaltung).
    private(set) var lastError: String?

    @ObservationIgnored private let fileURL: URL?

    /// Mitgelieferte zuerst, dann deine.
    var allTemplates: [BriefingTemplate] { BriefingTemplate.builtIns + customTemplates }

    init(fileURL: URL? = TemplateStore.defaultFileURL) {
        self.fileURL = fileURL
        load()
    }

    nonisolated static var defaultFileURL: URL? {
        #if DEBUG
        // Demo-Modus: nichts auf die Platte schreiben, nichts Echtes zeigen.
        if UserDefaults.standard.bool(forKey: "demo") { return nil }
        #endif
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: true) else { return nil }
        return base.appending(path: "Templates", directoryHint: .isDirectory)
            .appending(path: "templates.json", directoryHint: .notDirectory)
    }

    func template(id: String) -> BriefingTemplate? {
        allTemplates.first { $0.id == id }
    }

    // MARK: Bearbeiten

    /// Neue Vorlage anhängen bzw. vorhandene (gleiche ID) ersetzen. Mitgelieferte bleiben unverändert.
    func save(_ template: BriefingTemplate) {
        guard !template.isBuiltIn else { return }
        if let index = customTemplates.firstIndex(where: { $0.id == template.id }) {
            customTemplates[index] = template
        } else {
            customTemplates.append(template)
        }
        persist()
    }

    func delete(ids: Set<String>) {
        customTemplates.removeAll { ids.contains($0.id) }
        persist()
    }

    func move(from source: IndexSet, to destination: Int) {
        customTemplates.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    /// Kopie einer (auch mitgelieferten) Vorlage als eigene – noch nicht gespeichert (für den Editor:
    /// Abbrechen hinterlässt so keine Kopie).
    func makeCopy(of template: BriefingTemplate) -> BriefingTemplate {
        var copy = template
        copy.id = "custom." + UUID().uuidString.lowercased()
        copy.name = template.name + " (Kopie)"
        copy.isBuiltIn = false
        return copy
    }

    /// Kopie anlegen und gleich speichern.
    @discardableResult
    func duplicate(_ template: BriefingTemplate) -> BriefingTemplate {
        let copy = makeCopy(of: template)
        save(copy)
        return copy
    }

    // MARK: Speicher

    private func load() {
        guard let fileURL, FileManager.default.fileExists(atPath: fileURL.path()) else { return }
        let result = Self.decode(try? Data(contentsOf: fileURL))
        customTemplates = result.templates
        guard !result.isComplete else { return }
        // Nicht (ganz) lesbar: Die Datei beiseitelegen, statt sie beim nächsten Speichern zu überschreiben.
        let backup = Self.backupURL(for: fileURL)
        do {
            try FileManager.default.moveItem(at: fileURL, to: backup)
            if result.templates.isEmpty {
                lastError = "Deine Vorlagen konnten nicht gelesen werden. Die Datei liegt als „\(backup.lastPathComponent)“ daneben."
            } else {
                lastError = "Einige Vorlagen waren beschädigt. Die alte Datei liegt als „\(backup.lastPathComponent)“ daneben."
                persist(keepingError: true)
            }
        } catch {
            lastError = "Deine Vorlagen konnten nicht gelesen werden."
        }
    }

    /// Liest Vorlagen einzeln: Eine kaputte Vorlage kostet nicht alle anderen.
    nonisolated static func decode(_ data: Data?) -> (templates: [BriefingTemplate], isComplete: Bool) {
        struct Lossy: Decodable {
            let value: BriefingTemplate?
            init(from decoder: any Decoder) throws { value = try? BriefingTemplate(from: decoder) }
        }
        guard let data, let items = try? JSONDecoder().decode([Lossy].self, from: data) else { return ([], false) }
        let templates = items.compactMap(\.value).map { var t = $0; t.isBuiltIn = false; return t }
        return (templates, templates.count == items.count)
    }

    nonisolated static func backupURL(for fileURL: URL, date: Date = .now) -> URL {
        let stamp = Int(date.timeIntervalSince1970)
        return fileURL.deletingLastPathComponent()
            .appending(path: fileURL.lastPathComponent + ".corrupt-\(stamp)", directoryHint: .notDirectory)
    }

    private func persist(keepingError: Bool = false) {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(customTemplates).write(to: fileURL, options: [.atomic])
            if !keepingError { lastError = nil }
        } catch {
            lastError = "Deine Vorlagen konnten nicht gespeichert werden: \(error.localizedDescription)"
        }
    }
}

extension Draft {
    /// Vorlage auf ein (frisches) Briefing anwenden. Füllt nur leere Felder; Stimmung und Länge gelten dann als
    /// deine Wahl, damit „Gedanken sortieren“ sie nicht überschreibt.
    func apply(template: BriefingTemplate) {
        let before = briefing
        let result = template.apply(to: before)
        if result.notes != before.notes { notes = result.notes }
        let wasBlank = before.topic.trimmed.isEmpty && before.notes.trimmed.isEmpty
            && before.personalMoment.trimmed.isEmpty
        if wasBlank {
            mood = result.mood
            length = result.length
        }
        if result.category != before.category { category = result.category }
        updatedAt = Date()
    }
}
