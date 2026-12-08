import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Aktionen des gerade fokussierten Entwurfs – für die Menüleiste (Mac, iPad mit Tastatur).
struct DraftActions {
    var canPush: Bool
    var push: @MainActor () -> Void
    /// Läuft gerade ein KI-Schritt, den man stoppen kann?
    var canStop: Bool = false
    var stop: @MainActor () -> Void = {}
    var isInspectorShown: Bool = false
    var toggleInspector: (@MainActor () -> Void)?
    /// Kopf ausleeren: „Gedanken sortieren“ (⇧⌘K) – `pipeline.sortThoughts()`.
    var canSortThoughts: Bool = false
    var sortThoughts: @MainActor () -> Void = {}
    /// „Los, schreib!“ (⌘↩) – `pipeline.writeDirectly()` (ggf. mit Rückfrage, wenn schon Text da ist).
    var canWriteDirectly: Bool = false
    var writeDirectly: @MainActor () -> Void = {}
    /// „Erst Gliederung“ (⌥⌘↩) – `pipeline.makeOutline()`.
    var canOutlineFirst: Bool = false
    var outlineFirst: @MainActor () -> Void = {}
    /// Versionsverlauf öffnen (⌥⌘Y).
    var showHistory: (@MainActor () -> Void)?
}

/// Umschalter Text ↔ Vorschau des Editors (nur, solange der Editor zu sehen ist und nicht vom Falz geteilt wird).
struct EditorModeActions {
    var isPreview: Bool
    var toggle: @MainActor () -> Void
}

/// Monat blättern im Redaktionsplan – nur, solange der Plan den Fokus hat (sonst kollidiert ⌘←/⌘→ mit dem Texteditor).
struct CalendarActions {
    var previousMonth: @MainActor () -> Void
    var nextMonth: @MainActor () -> Void
    var today: @MainActor () -> Void
}

/// Ideen-Inbox: neue Idee tippen oder einsprechen.
struct IdeaActions {
    var newIdea: @MainActor () -> Void
    var dictate: @MainActor () -> Void
}

struct DraftActionsKey: FocusedValueKey {
    typealias Value = DraftActions
}

struct EditorModeActionsKey: FocusedValueKey {
    typealias Value = EditorModeActions
}

struct CalendarActionsKey: FocusedValueKey {
    typealias Value = CalendarActions
}

struct IdeaActionsKey: FocusedValueKey {
    typealias Value = IdeaActions
}

extension FocusedValues {
    var draftActions: DraftActions? {
        get { self[DraftActionsKey.self] }
        set { self[DraftActionsKey.self] = newValue }
    }

    var editorModeActions: EditorModeActions? {
        get { self[EditorModeActionsKey.self] }
        set { self[EditorModeActionsKey.self] = newValue }
    }

    var calendarActions: CalendarActions? {
        get { self[CalendarActionsKey.self] }
        set { self[CalendarActionsKey.self] = newValue }
    }

    var ideaActions: IdeaActions? {
        get { self[IdeaActionsKey.self] }
        set { self[IdeaActionsKey.self] = newValue }
    }
}

/// Menübefehle: Neuer Post (⌘N), Gedanken sortieren (⇧⌘K), Los, schreib! (⌘↩), Erst Gliederung (⌥⌘↩),
/// An WordPress senden (⌘⇧P), Schreiben stoppen (⌘.), Status abgleichen (⌘R), Details (⌥⌘I),
/// Text/Vorschau (⌥⌘P), Neue Idee (⌘⇧N), Einsprechen (⌥⌘D), Monat blättern (⌘←/⌘→), Heute (⌘T).
struct KopfstimmeCommands: Commands {
    let app: AppModel
    @FocusedValue(\.draftActions) private var draftActions
    @FocusedValue(\.editorModeActions) private var editorModeActions
    @FocusedValue(\.calendarActions) private var calendarActions
    @FocusedValue(\.ideaActions) private var ideaActions
    @Environment(\.openWindow) private var openWindow

    private static var hasOpenWindow: Bool {
        #if os(macOS)
        NSApplication.shared.windows.contains { $0.isVisible && !($0 is NSPanel) && $0.canBecomeMain }
        #else
        true
        #endif
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Neuer Post") {
                // Ohne offenes Fenster (Mac: letztes geschlossen) erst eins öffnen – es nimmt die Anfrage auf.
                if !Self.hasOpenWindow { openWindow(id: KopfstimmeApp.mainWindowID) }
                app.requestNewDraft()
            }
            .keyboardShortcut("n", modifiers: .command)
            Button("Neues Fenster") {
                openWindow(id: KopfstimmeApp.mainWindowID)
            }
            .keyboardShortcut("n", modifiers: [.command, .option])
            Button("Neue Idee") {
                ideaActions?.newIdea()
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(ideaActions == nil)
            Button("Idee einsprechen") {
                ideaActions?.dictate()
            }
            .keyboardShortcut("d", modifiers: [.command, .option])
            .disabled(ideaActions == nil)
        }
        CommandMenu("Post") {
            Button("Gedanken sortieren") {
                draftActions?.sortThoughts()
            }
            .keyboardShortcut("k", modifiers: [.command, .shift])
            .disabled(draftActions?.canSortThoughts != true)
            Button("Los, schreib!") {
                draftActions?.writeDirectly()
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(draftActions?.canWriteDirectly != true)
            Button("Erst Gliederung") {
                draftActions?.outlineFirst()
            }
            .keyboardShortcut(.return, modifiers: [.command, .option])
            .disabled(draftActions?.canOutlineFirst != true)
            Divider()
            Button("An WordPress senden") {
                draftActions?.push()
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .disabled(draftActions?.canPush != true)
            Button("Schreiben stoppen") {
                draftActions?.stop()
            }
            .keyboardShortcut(".", modifiers: .command)
            .disabled(draftActions?.canStop != true)
            Button("Status aus WordPress abgleichen") {
                // Direkt in WordPress veröffentlicht oder geplant? Phasen aller hochgeladenen Posts nachziehen.
                Task { await app.syncRemoteStatus(in: ModelContainerFactory.shared.mainContext, force: true) }
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(app.wordpress == nil)
            Divider()
            Button(draftActions?.isInspectorShown == true ? "Details ausblenden" : "Details einblenden") {
                draftActions?.toggleInspector?()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            .disabled(draftActions?.toggleInspector == nil)
            Button("Versionsverlauf…") {
                draftActions?.showHistory?()
            }
            .keyboardShortcut("y", modifiers: [.command, .option])
            .disabled(draftActions?.showHistory == nil)
            Button(editorModeActions?.isPreview == true ? "Text zeigen" : "Vorschau zeigen") {
                editorModeActions?.toggle()
            }
            .keyboardShortcut("p", modifiers: [.command, .option])
            .disabled(editorModeActions == nil)
        }
        CommandMenu("Plan") {
            Button("Vorheriger Monat") {
                calendarActions?.previousMonth()
            }
            .keyboardShortcut(.leftArrow, modifiers: .command)
            .disabled(calendarActions == nil)
            Button("Nächster Monat") {
                calendarActions?.nextMonth()
            }
            .keyboardShortcut(.rightArrow, modifiers: .command)
            .disabled(calendarActions == nil)
            Button("Heute") {
                calendarActions?.today()
            }
            .keyboardShortcut("t", modifiers: .command)
            .disabled(calendarActions == nil)
        }
    }
}
