import AppIntents

/// „Gedanke einsprechen“: öffnet Kopfstimme und startet sofort die Sprachaufnahme.
/// Für Aktionstaste, Siri, Spotlight und die Kurzbefehle-App.
struct CaptureThoughtIntent: AppIntent {
    static let title: LocalizedStringResource = "Gedanke einsprechen"
    static let description = IntentDescription("Öffnet Kopfstimme und nimmt sofort deinen Gedanken für einen neuen Post auf.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickCaptureRouter.shared.requestCapture()
        return .result()
    }
}

/// Fertige Kurzbefehle – ohne Einrichtung in Siri und auf der Aktionstaste verfügbar.
struct KopfstimmeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CaptureThoughtIntent(),
            phrases: [
                "Neuer Gedanke in \(.applicationName)",
                "Blogidee in \(.applicationName) einsprechen"
            ],
            shortTitle: "Gedanke einsprechen",
            systemImageName: "mic.badge.plus"
        )
        AppShortcut(
            intent: SaveIdeaIntent(),
            phrases: [
                "Idee in \(.applicationName) speichern",
                "Neue Blogidee in \(.applicationName)",
                "Merk dir eine Idee in \(.applicationName)"
            ],
            shortTitle: "Gedanke speichern",
            systemImageName: "note.text.badge.plus"
        )
    }
}
