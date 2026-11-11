import SwiftUI

/// Aktionen des gerade fokussierten Entwurfs – für die Menüleiste (Mac, iPad mit Tastatur).
struct DraftActions {
    var canPush: Bool
    var push: @MainActor () -> Void
}

struct DraftActionsKey: FocusedValueKey {
    typealias Value = DraftActions
}

extension FocusedValues {
    var draftActions: DraftActions? {
        get { self[DraftActionsKey.self] }
        set { self[DraftActionsKey.self] = newValue }
    }
}

/// Menübefehle: Neuer Post (⌘N) und An WordPress senden (⌘⇧P).
struct KopfstimmeCommands: Commands {
    let app: AppModel
    @FocusedValue(\.draftActions) private var draftActions

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Neuer Post") {
                app.requestNewDraft()
            }
            .keyboardShortcut("n", modifiers: .command)
        }
        CommandMenu("Post") {
            Button("An WordPress senden") {
                draftActions?.push()
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .disabled(draftActions?.canPush != true)
        }
    }
}
