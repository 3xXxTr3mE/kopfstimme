import SwiftUI
import SwiftData

/// Einstiegspunkt: ein Fenster mit RootView, auf dem Mac zusätzlich Einstellungen und Menübefehle.
@main
struct KopfstimmeApp: App {
    @State private var appModel = AppModel()
    @State private var quickCapture = QuickCaptureRouter.shared
    private let container: ModelContainer

    init() {
        #if DEBUG
        // Startargument `-initCloudKitSchema YES`: CloudKit-Schema anlegen (siehe CloudKitSchema.swift).
        if CloudKitSchema.isRequested { CloudKitSchema.initialize() }
        #endif
        container = DemoData.isActive ? DemoData.container() : ModelContainerFactory.make()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .quickCaptureSheet()
                .environment(appModel)
                .environment(quickCapture)
        }
        .modelContainer(container)
        .commands {
            KopfstimmeCommands(app: appModel)
        }
        #if os(macOS)
        .defaultSize(width: 1240, height: 820)
        #endif

        #if os(macOS)
        Settings {
            SettingsView()
                .environment(appModel)
                .modelContainer(container)
                .frame(minWidth: 520, idealWidth: 560, minHeight: 560, idealHeight: 680)
        }
        #endif
    }
}

/// Baut den SwiftData-Container: iCloud → dieselbe Datei nur lokal → im Speicher. Stürzt nie wegen fehlendem
/// iCloud ab, merkt sich aber, was passiert ist (`storageMode`, `storageError`), damit die UI warnen kann.
@MainActor
enum ModelContainerFactory {
    enum StorageMode: Equatable, Sendable {
        /// Normalfall: lokal gespeichert und per iCloud synchronisiert.
        case cloud
        /// iCloud ging nicht – dieselbe Datei, aber ohne Sync.
        case localOnly
        /// Nicht einmal die Datei ging – nichts wird gespeichert!
        case memoryOnly
        /// Beispieldaten (`DemoData`).
        case demo

        /// Hinweistext für ein Banner (`nil` = alles normal).
        var bannerText: String? {
            switch self {
            case .cloud, .demo: nil
            case .localOnly: "iCloud-Sync ist gerade aus – deine Entwürfe bleiben nur auf diesem Gerät."
            case .memoryOnly: "Speichern klappt gerade nicht – alles, was du jetzt schreibst, ist nach dem Beenden weg."
            }
        }
    }

    /// Wie der Container tatsächlich läuft (für ein Banner in der UI).
    private(set) static var storageMode: StorageMode = .cloud
    /// Fehlertext des fehlgeschlagenen Versuchs (für Details/Support), `nil` im Normalfall.
    private(set) static var storageError: String?

    static let storeName = "Kopfstimme"

    static func make() -> ModelContainer {
        let schema = Schema([Draft.self, DraftAttachment.self, StyleProfile.self])
        var errors: [String] = []

        do {
            let container = try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(storeName, schema: schema, cloudKitDatabase: .automatic)]
            )
            storageMode = .cloud
            repair(container)
            return container
        } catch {
            errors.append("iCloud: \(error.localizedDescription)")
        }
        // Gleicher Name = gleiche Datei → keine „verschwundenen“ Entwürfe, nur ohne Sync.
        do {
            let container = try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(storeName, schema: schema, cloudKitDatabase: .none)]
            )
            storageMode = .localOnly
            storageError = errors.joined(separator: "\n")
            repair(container)
            return container
        } catch {
            errors.append("Lokal: \(error.localizedDescription)")
        }
        storageMode = .memoryOnly
        storageError = errors.joined(separator: "\n")
        do {
            return try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
            )
        } catch {
            fatalError("SwiftData lässt sich nicht einmal im Speicher starten: \(error)")
        }
    }

    /// Für `DemoData`: Modus vermerken, damit kein Warn-Banner erscheint.
    static func markDemo() {
        storageMode = .demo
    }

    /// Einmalige Reparatur beim Start (statt im View-Body): Entwürfe, die beim Beenden mitten im Schreiben
    /// steckten, aus „Schreibt…“ holen; Dateigrößen alter Anhänge nachtragen.
    private static func repair(_ container: ModelContainer) {
        let context = container.mainContext
        let writing = Phase.writing.rawValue
        let stuck = (try? context.fetch(FetchDescriptor<Draft>(predicate: #Predicate { $0.phaseRaw == writing }))) ?? []
        for draft in stuck {
            if draft.markdown.nonEmpty != nil {
                draft.phase = .editing
            } else if let previous = Phase(rawValue: draft.previousPhaseRaw), previous != .writing {
                draft.phase = previous
            } else {
                draft.phase = draft.outline != nil ? .outline : .briefing
            }
        }
        let attachments = (try? context.fetch(FetchDescriptor<DraftAttachment>(predicate: #Predicate { $0.byteCount == 0 }))) ?? []
        for attachment in attachments { attachment.backfillByteCount() }
        if context.hasChanges { try? context.save() }
    }
}
