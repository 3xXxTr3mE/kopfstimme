import SwiftUI
import SwiftData

/// Einstiegspunkt: ein Fenster mit RootView, auf dem Mac zusätzlich Einstellungen und Menübefehle.
@main
struct KopfstimmeApp: App {
    @State private var appModel = AppModel()
    @State private var quickCapture = QuickCaptureRouter.shared
    @Environment(\.scenePhase) private var scenePhase
    private let container: ModelContainer
    /// Kennung des Hauptfensters – für „Neues Fenster“ und ⌘N ohne offenes Fenster (Mac).
    static let mainWindowID = "main"

    init() {
        // Ein Container für den ganzen Prozess – auch App Intents (z. B. „Idee speichern“) nutzen ihn.
        Hausschrift.register()
        #if canImport(UIKit)
        Hausschrift.applyUIKitAppearance()
        #endif
        container = ModelContainerFactory.shared
        PlanReminders.shared.start(container: container)
    }

    var body: some Scene {
        WindowGroup(id: KopfstimmeApp.mainWindowID) {
            RootView()
                .font(.sans())
                // Akzent des gewählten Themes als Tint (siehe `ThemeStore`).
                .paperThemed()
                #if os(macOS)
                // AppKit-Knöpfe übernehmen die Umgebungsschrift nicht – sonst stünden sie in SF.
                .buttonStyle(.hausschrift)
                #endif
                .quickCaptureSheet()
                .environment(appModel)
                .environment(quickCapture)
                #if DEBUG
                .preferredColorScheme(DemoData.appearance.flatMap { $0 == "dark" ? .dark : $0 == "light" ? .light : nil })
                #endif
                #if DEBUG && os(iOS)
                .task { await DemoLayoutProbe.apply() }
                #endif
        }
        .modelContainer(container)
        .onChange(of: scenePhase) { _, phase in
            // Änderungen am Plan können per iCloud von anderen Geräten gekommen sein.
            if phase == .active {
                PlanReminders.shared.refresh()
                // Fremde „Schreibt…“-Entwürfe ohne Lebenszeichen (Gerät abgestürzt/offline) wieder freigeben.
                ModelContainerFactory.repairStuckWriting(in: container.mainContext) { appModel.isPipelineRunning(for: $0) }
                // Inzwischen in WordPress veröffentlicht/geplant/zurückgezogen? Phase nachziehen.
                Task { await appModel.syncRemoteStatus(in: container.mainContext) }
                // Lokale Versionsverläufe längst gelöschter Entwürfe (auch auf anderen Geräten gelöscht) entfernen.
                if let ids = try? container.mainContext.fetch(FetchDescriptor<Draft>()).map(\.id) {
                    DraftHistoryStore.shared.pruneOrphans(existing: Set(ids))
                }
            }
        }
        .commands {
            KopfstimmeCommands(app: appModel)
        }
        #if os(macOS)
        .defaultSize(width: 1240, height: 820)
        #endif

        #if os(macOS)
        Settings {
            // Feste Größe wie bei Mac-Einstellungsfenstern üblich – die Tabs setzt `SettingsView` selbst.
            SettingsView()
                // Wie im Hauptfenster: `-demoAppearance` gilt auch für das Einstellungsfenster.
                #if DEBUG
                .preferredColorScheme(DemoData.appearance.flatMap { $0 == "dark" ? .dark : $0 == "light" ? .light : nil })
                #endif
                .font(.sans())
                .paperThemed()
                .buttonStyle(.hausschrift)
                .environment(appModel)
                .modelContainer(container)
        }
        .windowResizability(.contentSize)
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


    /// Der einzige Container im Prozess (App, App Intents, Export, Erinnerungen). Zwei CloudKit-Container
    /// auf demselben Store würden sich beim Sync in die Quere kommen – darum nur über diese Eigenschaft.
    /// Im Demo-Modus sind es die Beispieldaten im Arbeitsspeicher.
    static let shared: ModelContainer = {
        #if DEBUG
        // Startargument `-initCloudKitSchema YES`: CloudKit-Schema anlegen (siehe CloudKitSchema.swift).
        if CloudKitSchema.isRequested { CloudKitSchema.initialize() }
        #endif
        return DemoData.isActive ? DemoData.container() : make()
    }()

    /// Baut einen neuen Container – nur über `shared` aufrufen.
    private static func make() -> ModelContainer {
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

    /// Holt hängengebliebene „Schreibt…“-Entwürfe zurück: eigene (dieses Gerät), deren Pipeline hier nicht läuft,
    /// und fremde ohne Lebenszeichen seit `staleWritingInterval`. Beim Start, bei Rückkehr in den Vordergrund und
    /// beim Öffnen eines Entwurfs.
    static func repairStuckWriting(in context: ModelContext, save: Bool = true,
                                   isRunningHere: (UUID) -> Bool) {
        let writing = Phase.writing.rawValue
        let stuck = (try? context.fetch(FetchDescriptor<Draft>(predicate: #Predicate { $0.phaseRaw == writing }))) ?? []
        var changed = false
        for draft in stuck where repairIfStuck(draft, isRunningHere: isRunningHere(draft.id)) { changed = true }
        if save, changed { try? context.save() }
    }

    /// Einzelner Entwurf; `true`, wenn repariert.
    @discardableResult
    static func repairIfStuck(_ draft: Draft, isRunningHere: Bool, now: Date = .now) -> Bool {
        guard draft.phase == .writing, !isRunningHere else { return false }
        let isOwn = draft.writingDeviceID == DeviceIdentity.id
        guard isOwn || draft.isWritingStale(now: now) else { return false }
        let previous = Phase(rawValue: draft.previousPhaseRaw).flatMap { $0 == .writing ? nil : $0 }
        if draft.markdown.nonEmpty != nil {
            draft.phase = DraftPipeline.phaseWithText(wpPostID: draft.wpPostID, previous: previous)
        } else if let previous {
            draft.phase = previous
        } else {
            draft.phase = draft.outline != nil ? .outline : .briefing
        }
        draft.previousPhaseRaw = ""
        draft.writingDeviceID = nil
        return true
    }

    /// Einmalige Reparatur beim Start (statt im View-Body): Entwürfe, die beim Beenden mitten im Schreiben
    /// steckten, aus „Schreibt…“ holen; Dateigrößen alter Anhänge nachtragen.
    /// Repariert werden nur eigene Schreibvorgänge (dieses Gerät) oder solche ohne Lebenszeichen seit
    /// `staleWritingInterval` – sonst schreibt womöglich gerade ein anderes Gerät per iCloud mit.
    private static func repair(_ container: ModelContainer) {
        let context = container.mainContext
        // Beim Start läuft in diesem Prozess noch keine Pipeline.
        repairStuckWriting(in: context, save: false) { _ in false }
        let attachments = (try? context.fetch(FetchDescriptor<DraftAttachment>(predicate: #Predicate { $0.byteCount == 0 }))) ?? []
        for attachment in attachments { attachment.backfillByteCount() }
        if context.hasChanges { try? context.save() }
    }
}
