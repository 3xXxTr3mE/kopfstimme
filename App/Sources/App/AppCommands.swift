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
    /// „Claude am Rand“ (iPad/Mac) eingeblendet? `toggleInspector` fehlt auf dem iPhone.
    var isInspectorShown: Bool = false
    var toggleInspector: (@MainActor () -> Void)?
    /// „Veröffentlichen“-Blatt öffnen (⇧⌘P).
    var showPublish: (@MainActor () -> Void)?
    /// Kopf ausleeren: „Gedanken sortieren“ (⇧⌘K) – `pipeline.sortThoughts()`.
    var canSortThoughts: Bool = false
    var sortThoughts: @MainActor () -> Void = {}
    /// „Ganz schreiben“ aus den Notizen (⌘↩) – `pipeline.writeDirectly()` (ggf. mit Rückfrage).
    var canWriteDirectly: Bool = false
    var writeDirectly: @MainActor () -> Void = {}
    /// Versionsverlauf öffnen (⌥⌘Y).
    var showHistory: (@MainActor () -> Void)?
}

/// Vorschau ein/aus (der Editor selbst ist formatiert) (nur, solange der Editor zu sehen ist und nicht vom Falz geteilt wird).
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

struct DraftActionsKey: FocusedValueKey {
    typealias Value = DraftActions
}

struct EditorModeActionsKey: FocusedValueKey {
    typealias Value = EditorModeActions
}

/// Claude als Co-Autor (Menü „Claude“, ⌘1–⌘4) und Diktat in den Text (⌥⌘D) – nur bei offenem Text.
struct CoAuthorActions {
    var canAct: Bool
    var organize: @MainActor () -> Void
    var continueWriting: @MainActor () -> Void
    var askQuestions: @MainActor () -> Void
    var polish: @MainActor () -> Void
    var canDictate: Bool
    var dictate: @MainActor () -> Void
}

struct CoAuthorActionsKey: FocusedValueKey {
    typealias Value = CoAuthorActions
}

struct CalendarActionsKey: FocusedValueKey {
    typealias Value = CalendarActions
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

    var coAuthorActions: CoAuthorActions? {
        get { self[CoAuthorActionsKey.self] }
        set { self[CoAuthorActionsKey.self] = newValue }
    }

    var calendarActions: CalendarActions? {
        get { self[CalendarActionsKey.self] }
        set { self[CalendarActionsKey.self] = newValue }
    }
}

/// Menübefehle: Neuer Text (⌘N), Gedanke einsprechen bzw. in den Text sprechen (⌥⌘D), Claude (⌘1–⌘4),
/// Gedanken sortieren (⇧⌘K), Ganz schreiben (⌘↩),
/// Veröffentlichen … (⇧⌘P), Schreiben stoppen (⌘.), Status abgleichen (⌘R), Claude am Rand (⌥⌘I),
/// Text/Vorschau (⌥⌘P), Monat blättern (⌘←/⌘→), Heute (⌘T) – die Plan-Befehle nur bei sichtbarem Kalender.
struct KopfstimmeCommands: Commands {
    let app: AppModel
    @FocusedValue(\.draftActions) private var draftActions
    @FocusedValue(\.editorModeActions) private var editorModeActions
    @FocusedValue(\.calendarActions) private var calendarActions
    @FocusedValue(\.coAuthorActions) private var coAuthorActions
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
            Button("Neuer Text") {
                // Ohne offenes Fenster (Mac: letztes geschlossen) erst eins öffnen – es nimmt die Anfrage auf.
                if !Self.hasOpenWindow { openWindow(id: KopfstimmeApp.mainWindowID) }
                app.requestNewDraft()
            }
            .keyboardShortcut("n", modifiers: .command)
            Button("Neues Fenster") {
                openWindow(id: KopfstimmeApp.mainWindowID)
            }
            .keyboardShortcut("n", modifiers: [.command, .option])
            // Kontextabhängig: Bei offenem Text in den Text sprechen, sonst Schnellerfassung (neuer Text).
            Button(coAuthorActions != nil ? "In den Text sprechen" : "Gedanke einsprechen") {
                if let coAuthorActions {
                    if coAuthorActions.canDictate { coAuthorActions.dictate() }
                    return
                }
                if !Self.hasOpenWindow { openWindow(id: KopfstimmeApp.mainWindowID) }
                // Legt einen neuen Text mit dem Gesagten an (Schnellerfassung, wie Aktionstaste und Siri).
                QuickCaptureRouter.shared.requestCapture()
            }
            .disabled(coAuthorActions.map { !$0.canDictate } ?? false)
            .keyboardShortcut("d", modifiers: [.command, .option])
        }
        CommandMenu("Post") {
            Button("Gedanken sortieren") {
                draftActions?.sortThoughts()
            }
            .keyboardShortcut("k", modifiers: [.command, .shift])
            .disabled(draftActions?.canSortThoughts != true)
            Button("Ganz schreiben") {
                draftActions?.writeDirectly()
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(draftActions?.canWriteDirectly != true)
            Divider()
            Button("Veröffentlichen …") {
                draftActions?.showPublish?()
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .disabled(draftActions?.showPublish == nil)
            Button("Als Entwurf an WordPress senden") {
                draftActions?.push()
            }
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
            Button(draftActions?.isInspectorShown == true ? "Claude am Rand ausblenden" : "Claude am Rand einblenden") {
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
        CommandMenu("Claude") {
            Button("Ordnen") { coAuthorActions?.organize() }
                .keyboardShortcut("1", modifiers: .command)
                .disabled(coAuthorActions?.canAct != true)
            Button("Weiterschreiben") { coAuthorActions?.continueWriting() }
                .keyboardShortcut("2", modifiers: .command)
                .disabled(coAuthorActions?.canAct != true)
            Button("Nachfragen") { coAuthorActions?.askQuestions() }
                .keyboardShortcut("3", modifiers: .command)
                .disabled(coAuthorActions?.canAct != true)
            Button("Polieren") { coAuthorActions?.polish() }
                .keyboardShortcut("4", modifiers: .command)
                .disabled(coAuthorActions?.canAct != true)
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
