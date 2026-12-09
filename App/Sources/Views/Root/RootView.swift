import SwiftUI
import SwiftData

/// Was gerade offen ist (Text, Kalender, Details, Blätter) – überlebt den Wechsel zwischen Stapel- und
/// Split-Ansicht. Der passiert beim Auf- und Zuklappen des iPhone Duo, beim Drehen großer iPhones und bei schmal
/// gezogenen iPad-Fenstern; ohne das stündest du danach wieder in der leeren Liste.
@Observable @MainActor
final class RootSelection {
    /// Der zuletzt offene Text.
    var openDraftID: UUID?
    /// Redaktionsplan statt Liste (iPhone) bzw. in der Detailspalte (iPad, Mac, Duo).
    var showsCalendar = DemoData.section == "calendar"
    /// „Prüfen“ bzw. „Claude am Rand“ des offenen Textes eingeblendet – Randspalte (iPad/Mac), linke Falzseite
    /// (Duo aufgeklappt) oder Blatt `ReviewSheet` (iPhone). Liegt hier, damit der Zustand das Auf- und Zuklappen
    /// übersteht.
    var showsInspector = DemoData.showsReview
    /// Der gerade sichtbare Text – für das Prüfen-Blatt, das die Wurzel auf dem iPhone zeigt.
    var inspectorDraftID: UUID?
    /// „Veröffentlichen“-Blatt für diesen Text (alle Geräte, präsentiert von der Wurzel).
    var publishDraftID: UUID?
    /// Einstellungen als Blatt (iPhone, iPad, Duo). Auf dem Mac gibt's das Einstellungsfenster (⌘,).
    var showsSettings = ["settings", "voice", "appearance"].contains(DemoData.section ?? "")
    /// Kommentar-Inbox als Blatt – erreichbar über die Hinweiszeile der Liste.
    var showsComments = DemoData.section == "comments"
    /// Der Start-Sprung in den zuletzt bearbeiteten Text ist erledigt (je Fenster nur einmal).
    var didOpenOnLaunch = false
    /// Gesetzt, wenn die Split-Ansicht verschwindet (Duo zugeklappt): Die Stapel-Liste öffnet den offenen Text
    /// dann genau einmal wieder und setzt das Flag zurück.
    var reopensTextInStack = false

    /// Zeigt die Einstellungen und schließt dabei offene Details. Auf dem Mac stattdessen `SettingsLink`
    /// bzw. `SettingsJumpButton` nehmen.
    func openSettings() {
        showsInspector = false
        showsSettings = true
    }
}

/// Knopf, der zu den Einstellungen führt – Mac: Einstellungsfenster (`SettingsLink`),
/// iPhone/iPad/Duo: Einstellungs-Blatt über `RootSelection.openSettings()`.
struct SettingsJumpButton: View {
    let title: String
    #if os(iOS)
    @Environment(RootSelection.self) private var rootSelection
    @Environment(\.dismiss) private var dismiss
    /// In einem Sheet erst das Sheet schließen, dann springen.
    var dismissesSheet = false
    #endif

    var body: some View {
        #if os(macOS)
        SettingsLink { Text(title) }
        #else
        Button(title) {
            if dismissesSheet {
                dismiss()
                // Erst nach dem Schließen – zwei Blätter auf einmal blockieren sich.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(450))
                    rootSelection.openSettings()
                }
            } else {
                rootSelection.openSettings()
            }
        }
        #endif
    }
}

extension EnvironmentValues {
    /// iPhone Duo aufgeklappt: Der Text zeigt seine Details nicht als eigene Spalte, sondern die
    /// Wurzel stellt sie auf die andere Falzseite (`RootSelection.showsInspector`).
    @Entry var showsInspectorBesideDraft = false
}

/// Wurzel: iPhone → Liste „Texte“ im Stapel (Start im zuletzt bearbeiteten Text), iPad/Mac → Liste als
/// Seitenleiste neben dem Text. Keine Tab-Leiste: Schreiben ist die Mitte, alles andere ist einen Schritt entfernt.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var modelContext
    @Environment(QuickCaptureRouter.self) private var quickCapture
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @State private var showOnboarding = false
    /// Bestandsnutzer ohne Einwilligung bekommen nur den Datenschutz-Schritt.
    @State private var consentOnly = false
    @AppStorage("aiConsentGiven") private var aiConsentGiven = false
    @State private var rootSelection = RootSelection()

    var body: some View {
        Group {
            #if os(iOS)
            if horizontalSizeClass == .compact {
                PhoneRootView()
            } else {
                SplitRootView()
            }
            #else
            SplitRootView()
            #endif
        }
        #if os(iOS)
        // Prüfen-Blatt auf dem iPhone hier an der Wurzel: Es übersteht das Aufklappen des Duo und schließt
        // dabei sauber (auf dem aufgeklappten Duo steht „Prüfen“ dann links vom Falz).
        .sheet(isPresented: Binding(
            get: { horizontalSizeClass == .compact && rootSelection.showsInspector && rootSelection.inspectorDraftID != nil },
            set: { if !$0, horizontalSizeClass == .compact { rootSelection.showsInspector = false } }
        )) {
            if let id = rootSelection.inspectorDraftID {
                ReviewSheet(draftID: id)
                    .environment(rootSelection)
                    .measuresDisplayFold()
            }
        }
        .sheet(isPresented: Bindable(rootSelection).showsSettings) {
            SettingsSheet(opensVoice: DemoData.section == "voice", opensAppearance: DemoData.section == "appearance")
                .environment(rootSelection)
                .measuresDisplayFold()
        }
        #endif
        .sheet(isPresented: Binding(
            get: { rootSelection.publishDraftID != nil },
            set: { if !$0 { rootSelection.publishDraftID = nil } }
        )) {
            if let id = rootSelection.publishDraftID {
                PublishSheet(draftID: id)
                    .environment(rootSelection)
                    .measuresDisplayFold()
            }
        }
        .sheet(isPresented: Bindable(rootSelection).showsComments) {
            CommentsSheet()
                .environment(rootSelection)
                .measuresDisplayFold()
        }
        .environment(rootSelection)
        // iPhone Duo: Falz einmal je Fenster messen und als `\.displayFold` weitergeben.
        .measuresDisplayFold()
        .task {
            // Erst klären, ob das Onboarding kommt – solange wartet ein „Gedanke einsprechen“-Sheet.
            // Demo-Modus (Screenshots/Simulator): Einwilligung überspringen, aber nicht speichern.
            if app.isOnboarded, aiConsentGiven || DemoData.isActive {
                quickCapture.releaseCapture()
            } else {
                quickCapture.holdCapture()
                consentOnly = app.isOnboarded
                showOnboarding = true
            }
            await app.bootstrap()
            // Status aus WordPress abgleichen – gleich und dann regelmäßig, solange das Fenster offen ist
            // (Posts können jederzeit direkt in WordPress veröffentlicht werden).
            while !Task.isCancelled {
                await app.syncRemoteStatus(in: modelContext)
                try? await Task.sleep(for: RemoteStatusSync.pollInterval)
            }
        }
        .sheet(isPresented: $showOnboarding, onDismiss: {
            // onDismiss kommt erst nach der Animation – dann kann das nächste Sheet sicher hoch.
            quickCapture.releaseCapture()
            // Onboarding gerade abgeschlossen: gleich ein leeres Blatt zum Losschreiben (beim Kaltstart ohne
            // Daten legt die Liste selbst keins an).
            if !consentOnly, app.isOnboarded, DemoData.section == nil { app.requestNewDraft() }
        }) {
            OnboardingView(consentOnly: consentOnly)
                .interactiveDismissDisabled()
                .measuresDisplayFold()
        }
    }
}

#if os(iOS)
/// iPhone: die Liste „Texte“ als Wurzel des Stapels – beim Start springt sie in den zuletzt bearbeiteten Text.
/// Der Zurück-Knopf im Text heißt deshalb „Texte“.
struct PhoneRootView: View {
    var body: some View {
        NavigationStack {
            TextListView(opensLastTextOnLaunch: true)
                .toolbarTitleDisplayMode(.inlineLarge)
        }
    }
}

/// Einstellungen als Blatt mit „Fertig“ – „Deine Stimme“ liegt darin als eigene Seite.
private struct SettingsSheet: View {
    var opensVoice = false
    var opensAppearance = false
    @Environment(RootSelection.self) private var rootSelection
    @State private var showsVoice = false
    @State private var showsAppearance = false

    var body: some View {
        NavigationStack {
            SettingsView().paperFormBackground()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fertig") { rootSelection.showsSettings = false }
                        .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                    }
                }
                .navigationDestination(isPresented: $showsVoice) { StyleView() }
                .navigationDestination(isPresented: $showsAppearance) { AppearanceSettingsView() }
        }
        .task {
            // Demo `-demoSection voice|appearance`: erst nach dem Aufbau des Stapels pushen.
            guard opensVoice || opensAppearance, !showsVoice, !showsAppearance else { return }
            try? await Task.sleep(for: .milliseconds(400))
            if opensVoice { showsVoice = true } else { showsAppearance = true }
        }
    }
}
#endif

/// Kommentar-Inbox als Blatt mit „Fertig“.
private struct CommentsSheet: View {
    @Environment(RootSelection.self) private var rootSelection

    var body: some View {
        NavigationStack {
            CommentInboxView().paperFormBackground()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fertig") { rootSelection.showsComments = false }
                        .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 640, idealWidth: 760, minHeight: 520, idealHeight: 640)
        #endif
    }
}

/// iPad, Mac, Duo aufgeklappt: Liste „Texte“ als Seitenleiste, rechts der Text – oder der Redaktionsplan.
struct SplitRootView: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \Draft.updatedAt, order: .reverse) private var drafts: [Draft]
    @Environment(RootSelection.self) private var rootSelection
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif
    @State private var selectedDraftID: UUID?
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic

    private var selectedDraft: Draft? {
        guard let selectedDraftID else { return nil }
        return drafts.first { $0.id == selectedDraftID }
    }

    /// iPhone Duo aufgeklappt (iPhone-Hardware mit regulärer Breite).
    private var isPhoneWide: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }

    var body: some View {
        Group {
            if isPhoneWide {
                // Wie ein aufgeschlagenes Buch: links Liste (bzw. Details), rechts der Text – die Grenze
                // liegt genau auf dem Falz. Bewusst ohne NavigationSplitView: Die legt auf iPhone-Hardware
                // ihre Spalten nicht auf den Falz und überlagert bzw. quetscht den Text.
                FoldSplitPanes(minimum: 280, firstFill: Paper.margin, secondFill: Paper.ground) {
                    leadingPane
                } second: {
                    trailingPane
                } single: {
                    HStack(spacing: 0) {
                        leadingPane.frame(width: 340)
                        Divider().ignoresSafeArea()
                        trailingPane
                    }
                }
                .environment(\.showsInspectorBesideDraft, true)
                .onChange(of: selectedDraftID) { _, new in
                    if new == nil { rootSelection.showsInspector = false }
                }
            } else {
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    TextListView(selection: $selectedDraftID)
                        #if os(macOS)
                        .navigationSplitViewColumnWidth(min: 260, ideal: 320)
                        #else
                        .navigationSplitViewColumnWidth(min: 280, ideal: 340)
                        #endif
                } detail: {
                    detailColumn
                }
            }
        }
        .onAppear {
            #if os(macOS)
            if ["settings", "voice", "appearance"].contains(DemoData.section ?? "") { openSettings() }
            #endif
            if let id = rootSelection.openDraftID, drafts.contains(where: { $0.id == id }) {
                // Nach dem Wechsel aus der Stapel-Ansicht (z. B. Duo aufgeklappt) dort weitermachen.
                selectedDraftID = id
            } else if DemoData.opensDraft {
                selectedDraftID = drafts.first { DemoData.isOpenTarget($0) }?.id
            } else if !rootSelection.didOpenOnLaunch, DemoData.section == nil {
                // Schreiben ist die Mitte: gleich im zuletzt bearbeiteten Text starten.
                selectedDraftID = TextListView.lastWorkedOn(in: drafts)?.id
            }
            rootSelection.didOpenOnLaunch = true
            // iPad hochkant: `.automatic` zeigt beim Start nur den leeren Platzhalter – ohne offenen Text
            // deshalb die Liste einblenden.
            if !isPhoneWide, selectedDraftID == nil { columnVisibility = .all }
        }
        .onDisappear {
            rootSelection.reopensTextInStack = rootSelection.openDraftID != nil
        }
        // Text gelöscht (Detailansicht setzt `openDraftID` zurück): Auswahl mit zurücksetzen.
        .onChange(of: rootSelection.openDraftID) { _, new in
            if new == nil, selectedDraftID != nil { selectedDraftID = nil }
        }
        .onChange(of: selectedDraftID) { _, new in
            rootSelection.openDraftID = new
            // Ein Text aus der Liste (oder dem Kalender) gewählt: der Text kommt nach vorn.
            if new != nil { rootSelection.showsCalendar = false }
        }
    }

    @ViewBuilder
    private var detailColumn: some View {
        if rootSelection.showsCalendar {
            if isPhoneWide {
                NavigationStack { EditorialCalendarView(selection: $selectedDraftID).background(Paper.ground) }
            } else {
                EditorialCalendarView(selection: $selectedDraftID).background(Paper.ground)
            }
        } else if let draft = selectedDraft {
            if isPhoneWide {
                // Duo: eigene Falzseite ohne NavigationSplitView – braucht ihren eigenen Stapel für die Leiste.
                NavigationStack {
                    DraftDetailView(draft: draft)
                }
                .id(draft.id)
            } else {
                // iPad/Mac: Die Detailspalte bringt ihre Leiste selbst mit. Ein verschachtelter NavigationStack
                // ließ auf dem iPad alle Knöpfe des Textes verschwinden.
                DraftDetailView(draft: draft)
                    .id(draft.id)
            }
        } else {
            emptyDetail
                .centeredClearOfFold()
        }
    }

    /// „Tipp … an“ auf Touch-Geräten, „Wähl … aus“ auf dem Mac.
    static func pickText(_ object: String, then purpose: String) -> String {
        #if os(macOS)
        "Wähl \(object) aus, \(purpose)."
        #else
        "Tipp \(object) an, \(purpose)."
        #endif
    }

    /// Leere Detailspalte – auf Papier und in der Hausschrift wie der Rest (sonst weiß in Systemschrift).
    private var emptyDetail: some View {
        ContentUnavailableView {
            Label {
                Text("Kein Text geöffnet").font(.sans(.title2, weight: .bold))
            } icon: {
                Image(systemName: "doc.text")
            }
            .foregroundStyle(Paper.ink)
        } description: {
            Group {
                #if os(macOS)
                Text("Wähl links einen Text aus oder fang mit ⌘N einen neuen an.")
                #else
                Text("Wähl einen Text aus oder fang einen neuen an.")
                #endif
            }
            .font(.sans(.body))
            .foregroundStyle(Paper.inkSecondary)
        } actions: {
            Button {
                app.requestNewDraft()
            } label: {
                // Papierfarbe statt Weiß: Auf dem hellen Braun des Dunkelmodus wäre Weiß kaum lesbar.
                Text("Neuer Text").font(.sans(.body, weight: .medium)).foregroundStyle(Paper.ground)
            }
            .buttonStyle(.hausschriftProminent)
            .tint(Paper.accent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paper.ground)
    }

    /// iPhone Duo, linke Falzseite: die Liste – oder „Prüfen“ zum offenen Text.
    @ViewBuilder
    private var leadingPane: some View {
        if rootSelection.showsInspector, let draft = selectedDraft {
            NavigationStack {
                ReviewPanel(draft: draft, pipeline: app.pipeline(for: draft))
                    .navigationTitle("Prüfen")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fertig") { rootSelection.showsInspector = false }
                            .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                        }
                    }
            }
            .id(draft.id)
        } else {
            NavigationStack {
                TextListView(selection: $selectedDraftID)
            }
        }
    }

    /// iPhone Duo, rechte Falzseite: der Text bzw. der Kalender.
    private var trailingPane: some View {
        detailColumn
    }
}
