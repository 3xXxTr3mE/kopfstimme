import SwiftUI
import SwiftData

/// Einstiegspunkt: ein Fenster mit RootView, auf dem Mac zusätzlich Einstellungen und Menübefehle.
@main
struct KopfstimmeApp: App {
    @State private var appModel = AppModel()
    @State private var quickCapture = QuickCaptureRouter.shared
    private let container = ModelContainerFactory.make()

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

/// Baut den SwiftData-Container: iCloud → nur lokal → im Speicher. Stürzt nie wegen fehlendem iCloud ab.
enum ModelContainerFactory {
    static func make() -> ModelContainer {
        let schema = Schema([Draft.self, DraftAttachment.self, StyleProfile.self])

        if let container = try? ModelContainer(
            for: schema,
            configurations: [ModelConfiguration("Kopfstimme", schema: schema, cloudKitDatabase: .automatic)]
        ) {
            return container
        }
        if let container = try? ModelContainer(
            for: schema,
            configurations: [ModelConfiguration("KopfstimmeLokal", schema: schema, cloudKitDatabase: .none)]
        ) {
            return container
        }
        do {
            return try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
            )
        } catch {
            fatalError("SwiftData lässt sich nicht einmal im Speicher starten: \(error)")
        }
    }
}
