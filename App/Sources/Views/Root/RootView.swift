import SwiftUI
import SwiftData

/// Was gerade offen ist (Bereich, Entwurf) – überlebt den Wechsel zwischen Tab- und Split-Ansicht.
/// Der passiert beim Auf- und Zuklappen des iPhone Duo, beim Drehen großer iPhones und bei schmal
/// gezogenen iPad-Fenstern; ohne das stündest du danach wieder in der leeren Entwurfsliste.
@Observable @MainActor
final class RootSelection {
    /// `SidebarSection.rawValue` des zuletzt gezeigten Bereichs.
    var area: String?
    /// Der zuletzt offene Entwurf.
    var openDraftID: UUID?
    /// Details des offenen Entwurfs eingeblendet – Spalte (iPad/Mac), linke Falzseite (Duo aufgeklappt)
    /// oder Sheet (iPhone). Liegt hier, damit der Zustand das Auf- und Zuklappen übersteht.
    var showsInspector = DemoData.showsInspector
    /// Der gerade sichtbare Entwurf – für das Details-Sheet, das die Wurzel auf dem iPhone zeigt, und um dort
    /// „Neuer Gedanke“ über der Tab-Leiste auszublenden.
    var inspectorDraftID: UUID?
    /// Zählt Anfragen „Einstellungen zeigen“ – die Wurzel springt bei jeder Erhöhung einmal hin.
    private(set) var settingsRequest = 0

    /// Springt live zu den Einstellungen (iPhone: Tab, iPad/Duo: Seitenleisten-Bereich) und schließt
    /// dabei offene Details. Auf dem Mac stattdessen `SettingsLink` bzw. `SettingsJumpButton` nehmen.
    func openSettings() {
        showsInspector = false
        settingsRequest += 1
    }
}

/// Knopf, der zu den Einstellungen führt – Mac: Einstellungsfenster (`SettingsLink`),
/// iPhone/iPad/Duo: Tab bzw. Bereich „Einstellungen“ über `RootSelection.openSettings()`.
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
            if dismissesSheet { dismiss() }
            rootSelection.openSettings()
        }
        #endif
    }
}

extension EnvironmentValues {
    /// iPhone Duo aufgeklappt: Der Entwurf zeigt seine Details nicht als eigene Spalte, sondern die
    /// Wurzel stellt sie auf die andere Falzseite (`RootSelection.showsInspector`).
    @Entry var showsInspectorBesideDraft = false
}

/// Wurzel: iPhone → Tabs, iPad/Mac → dreispaltige Split-Ansicht. Zeigt beim ersten Start das Onboarding.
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
        // Details-Sheet auf dem iPhone hier an der Wurzel: Sie übersteht das Aufklappen des Duo und schließt
        // das Sheet dabei sauber (auf dem aufgeklappten Duo stehen die Details dann links vom Falz).
        .sheet(isPresented: Binding(
            get: { horizontalSizeClass == .compact && rootSelection.showsInspector && rootSelection.inspectorDraftID != nil },
            set: { if !$0, horizontalSizeClass == .compact { rootSelection.showsInspector = false } }
        )) {
            if let id = rootSelection.inspectorDraftID {
                CompactInspectorSheet(draftID: id)
                    .environment(rootSelection)
                    .measuresDisplayFold()
            }
        }
        #endif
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
        }) {
            OnboardingView(consentOnly: consentOnly)
                .interactiveDismissDisabled()
                .measuresDisplayFold()
        }
    }
}

/// Bereiche der Seitenleiste.
enum SidebarSection: String, Hashable, CaseIterable, Identifiable {
    case drafts, ideas, plan, scheduled, published, comments, style, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .drafts: "Entwürfe"
        case .ideas: "Ideen"
        case .plan: "Redaktionsplan"
        case .scheduled: "Geplant"
        case .published: "Veröffentlicht"
        case .comments: "Kommentare"
        case .style: "Stil"
        case .settings: "Einstellungen"
        }
    }

    var symbol: String {
        switch self {
        case .drafts: "square.and.pencil"
        case .ideas: "lightbulb"
        case .plan: "calendar"
        case .scheduled: "calendar.badge.clock"
        case .published: "checkmark.seal"
        case .comments: "bubble.left.and.text.bubble.right"
        case .style: "wand.and.sparkles"
        case .settings: "gearshape"
        }
    }

    /// iPad/Mac: Bereich ohne Liste/Detail-Paar – bekommt die ganze Fläche neben der Seitenleiste.
    var usesFullWidth: Bool {
        switch self {
        case .plan, .comments, .style, .settings: true
        default: false
        }
    }

    var filter: DraftFilter? {
        switch self {
        case .drafts: .inProgress
        case .scheduled: .scheduled
        case .published: .published
        case .ideas, .plan, .comments, .style, .settings: nil
        }
    }

    /// Gehört der Entwurf in die Liste dieses Bereichs? (Plan, Stil, Einstellungen haben keine Liste.)
    func contains(_ draft: Draft) -> Bool {
        switch self {
        case .ideas: draft.isIdea
        case .drafts, .scheduled, .published: filter?.includes(draft.phase) ?? false
        case .plan, .comments, .style, .settings: true
        }
    }

    /// Auf dem Mac gibt's Einstellungen im App-Menü (⌘,).
    static var visible: [SidebarSection] {
        #if os(macOS)
        return [.drafts, .ideas, .plan, .scheduled, .published, .comments, .style]
        #else
        return allCases
        #endif
    }
}

/// iPad & Mac: Seitenleiste · Liste · Entwurf (+ Inspector im Entwurf).
struct SplitRootView: View {
    @Environment(AppModel.self) private var app
    @Environment(QuickCaptureRouter.self) private var quickCapture
    @Query(sort: \Draft.updatedAt, order: .reverse) private var drafts: [Draft]
    @Environment(RootSelection.self) private var rootSelection
    @State private var section: SidebarSection? = Self.initialSection
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif

    /// Startbereich (Demo: `-demoSection`). Auf dem Mac sind die Einstellungen ein eigenes Fenster – dort
    /// öffnet `-demoSection settings` das Fenster (siehe `onAppear`), die Seitenleiste bleibt bei den Entwürfen.
    private static var initialSection: SidebarSection {
        let demo = DemoData.section.flatMap(SidebarSection.init(rawValue:))
        #if os(macOS)
        if demo == .settings { return .drafts }
        #endif
        return demo ?? .drafts
    }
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
                // Wie ein aufgeschlagenes Buch: links Liste (bzw. Details), rechts der Entwurf – die Grenze
                // liegt genau auf dem Falz. Bewusst ohne NavigationSplitView: Die legt auf iPhone-Hardware
                // ihre Spalten nicht auf den Falz und überlagert bzw. quetscht den Entwurf.
                FoldSplitPanes(minimum: 280) {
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
            } else if section?.usesFullWidth == true {
                // Plan, Stil, Einstellungen: Seitenleiste + eine breite Fläche. In der dreispaltigen Ansicht
                // klemmte der Kalender in der schmalen Listenspalte, und rechts stand nur ein Platzhalter.
                // Ein Entwurf aus dem Plan öffnet sich hier per Push (mit Zurück zum Kalender).
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    sidebar
                } detail: {
                    NavigationStack {
                        fullWidthContent
                    }
                    .id(section)
                }
            } else {
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    sidebar
                } content: {
                    sectionContent
                        .modifier(ContentColumnWidth(ideal: 340))
                } detail: {
                    detailColumn
                }
            }
        }
        .onAppear {
            #if os(macOS)
            if DemoData.section == "settings" { openSettings() }
            #endif
            if DemoData.opensDraft {
                selectedDraftID = drafts.first { DemoData.isOpenTarget($0) }?.id
            }
            // Nach dem Wechsel aus der Tab-Ansicht (z. B. Duo aufgeklappt) dort weitermachen.
            if let area = rootSelection.area.flatMap(SidebarSection.init(rawValue:)) { section = area }
            if let id = rootSelection.openDraftID, drafts.contains(where: { $0.id == id }) { selectedDraftID = id }
            // iPad hochkant: `.automatic` zeigt beim Start nur „Kein Entwurf ausgewählt“ – ohne offenen
            // Entwurf deshalb Seitenleiste und Liste einblenden.
            if !isPhoneWide, selectedDraftID == nil { columnVisibility = .all }
        }
        .onChange(of: section) { _, new in
            rootSelection.area = new?.rawValue
            // Rechts keinen Entwurf stehen lassen, der in der neuen Liste gar nicht vorkommt.
            if let draft = selectedDraft, let new, !new.contains(draft) { selectedDraftID = nil }
        }
        #if os(iOS)
        .onChange(of: rootSelection.settingsRequest) { section = .settings }
        #endif
        .onChange(of: selectedDraftID) { _, new in rootSelection.openDraftID = new }
        .onChange(of: app.pendingNewDraft) {
            if app.pendingNewDraft, section?.filter == nil || section == .scheduled || section == .published {
                section = .drafts
            }
        }
        .onChange(of: quickCapture.createdDraftID) { _, id in
            // Eingesprochener Gedanke → Seitenleiste „Ideen“, neue Idee ausgewählt.
            guard let id else { return }
            _ = quickCapture.consumeIdeaHighlight()
            section = .ideas
            selectedDraftID = id
            Announcer.announce("Neue Idee gespeichert – sie steht oben in „Ideen“.")
        }
    }

    private var sidebar: some View {
        List(SidebarSection.visible, selection: $section) { item in
            Label(item.title, systemImage: item.symbol)
                .modifier(SidebarBadge(isComments: item == .comments))
                .tag(item)
        }
        .navigationTitle("Kopfstimme")
        #if os(macOS)
        .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        #endif
    }

    /// Breite Bereiche (iPad/Mac, zweispaltig). Der Plan öffnet Entwürfe per Push im eigenen Stapel.
    @ViewBuilder
    private var fullWidthContent: some View {
        switch section {
        case .plan:
            EditorialCalendarView()
        case .comments:
            CommentInboxView()
        case .style:
            StyleView()
        case .settings:
            SettingsView()
        default:
            EmptyView()
        }
    }

    /// Inhalt des gewählten Bereichs (Liste, Ideen, Plan, Stil, Einstellungen).
    @ViewBuilder
    private var sectionContent: some View {
        switch section {
        case .drafts, .scheduled, .published:
            DraftListView(filter: section?.filter ?? .inProgress,
                          selection: $selectedDraftID,
                          handlesNewDraftRequests: true,
                          isSearchable: true)
        case .ideas:
            IdeasInboxView(selection: $selectedDraftID)
        case .plan:
            EditorialCalendarView(selection: $selectedDraftID)
        case .comments:
            CommentInboxView()
        case .style:
            StyleView()
        case .settings:
            SettingsView()
        case nil:
            ContentUnavailableView("Wähl links einen Bereich", systemImage: "sidebar.left")
                .centeredClearOfFold()
        }
    }

    @ViewBuilder
    private var detailColumn: some View {
        if let draft = selectedDraft {
            if isPhoneWide {
                // Duo: eigene Falzseite ohne NavigationSplitView – braucht ihren eigenen Stapel für die Leiste.
                NavigationStack {
                    DraftDetailView(draft: draft)
                }
                .id(draft.id)
            } else {
                // iPad/Mac: Die Detailspalte bringt ihre Leiste selbst mit. Ein verschachtelter NavigationStack
                // ließ auf dem iPad alle Knöpfe des Entwurfs verschwinden (Text/Vorschau, Teilen, Details).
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

    /// Platzhalter der Detailspalte – passend zum Bereich, damit z. B. neben den Einstellungen
    /// nicht „Kein Entwurf ausgewählt“ steht.
    @ViewBuilder
    private var emptyDetail: some View {
        switch section {
        case .ideas:
            ContentUnavailableView("Keine Idee ausgewählt", systemImage: "lightbulb",
                                   description: Text(Self.pickText("eine Idee", then: "um sie auszuarbeiten")))
        case .plan:
            // Nur noch auf dem aufgeklappten Duo – dort steht der Kalender links vom Falz.
            ContentUnavailableView("Nichts ausgewählt", systemImage: "calendar",
                                   description: Text(Self.pickText("einen Termin", then: "um den Entwurf zu öffnen")))
        case .style:
            ContentUnavailableView("Dein Stil", systemImage: SidebarSection.style.symbol,
                                   description: Text("Hier lernt Claude aus deinen Posts, wie du schreibst."))
        case .settings:
            ContentUnavailableView("Einstellungen", systemImage: SidebarSection.settings.symbol,
                                   description: Text("Claude-Key, WordPress und Schreibvorgaben richtest du hier ein."))
        case .comments:
            ContentUnavailableView("Kommentare", systemImage: SidebarSection.comments.symbol,
                                   description: Text(Self.pickText("einen Kommentar", then: "um zu antworten")))
        case .scheduled, .published:
            // Hier entsteht kein neuer Post – also auch kein Hinweis auf ⌘N.
            ContentUnavailableView("Kein Post ausgewählt", systemImage: "doc.text",
                                   description: Text(Self.pickText("einen Post", then: "um ihn zu öffnen")))
        default:
            ContentUnavailableView {
                Label("Kein Entwurf ausgewählt", systemImage: "doc.text")
            } description: {
                #if os(macOS)
                Text("Wähl einen Entwurf aus oder fang mit ⌘N einen neuen an.")
                #else
                Text("Wähl einen Entwurf aus oder fang einen neuen an.")
                #endif
            }
        }
    }

    /// iPhone Duo, linke Falzseite: Bereich mit Liste – oder die Details des offenen Entwurfs.
    @ViewBuilder
    private var leadingPane: some View {
        if rootSelection.showsInspector, let draft = selectedDraft {
            NavigationStack {
                InspectorView(draft: draft, pipeline: app.pipeline(for: draft))
                    .navigationTitle("Details")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fertig") { rootSelection.showsInspector = false }
                        }
                    }
            }
            .id(draft.id)
        } else {
            NavigationStack {
                sectionContent
                    .toolbar {
                        ToolbarItem(placement: .navigation) { sectionMenu }
                    }
            }
        }
    }

    /// iPhone Duo, rechte Falzseite: der Entwurf.
    private var trailingPane: some View {
        detailColumn
    }

    /// Bereichswahl in der Zwei-Spalten-Ansicht (iPhone Duo) – ersetzt die Seitenleiste.
    private var sectionMenu: some View {
        Menu {
            Picker("Bereich", selection: $section) {
                ForEach(SidebarSection.visible) { item in
                    Label(item.title, systemImage: item.symbol).tag(Optional(item))
                }
            }
        } label: {
            Label(section?.title ?? "Bereich", systemImage: "rectangle.stack")
        }
        .accessibilityLabel("Bereich wählen, aktuell \(section?.title ?? "keiner")")
    }
}

/// Plakette „ausstehende Kommentare“ nur am Bereich „Kommentare“.
private struct SidebarBadge: ViewModifier {
    let isComments: Bool

    func body(content: Content) -> some View {
        if isComments {
            content.modifier(CommentBadgeModifier())
        } else {
            content
        }
    }
}

/// Breite der mittleren Spalte (iPad, Mac).
private struct ContentColumnWidth: ViewModifier {
    let ideal: CGFloat

    func body(content: Content) -> some View {
        content.navigationSplitViewColumnWidth(min: 280, ideal: ideal)
    }
}

#if os(iOS)
/// iPhone: Tabs mit Suche, minimierender Tab-Leiste und Status-Kapsel.
struct PhoneRootView: View {
    enum AppTab: Hashable { case drafts, plan, style, settings, search }

    @Environment(AppModel.self) private var app
    @Environment(QuickCaptureRouter.self) private var quickCapture
    @Environment(RootSelection.self) private var rootSelection
    @State private var tab: AppTab = Self.initialTab

    private static func tab(for area: SidebarSection) -> AppTab {
        switch area {
        case .drafts: .drafts
        case .ideas, .plan, .scheduled, .published, .comments: .plan
        case .style: .style
        case .settings: .settings
        }
    }

    private static func area(for tab: AppTab) -> SidebarSection? {
        switch tab {
        case .drafts: .drafts
        case .plan: .plan
        case .style: .style
        case .settings: .settings
        case .search: nil
        }
    }

    /// Starttab – `.drafts`, außer der Demo-Modus wünscht einen anderen.
    private static var initialTab: AppTab {
        switch DemoData.section {
        case "plan", "ideas", "scheduled", "published", "comments": .plan
        case "style": .style
        case "settings": .settings
        default: .drafts
        }
    }

    private var accessoryClearance: AccessoryClearance {
        AccessoryClearance(isEnabled: rootSelection.inspectorDraftID == nil)
    }

    var body: some View {
        // Große Titel in der Zeile der Symbolleiste (`.inlineLarge`) – sonst steht der Titel unter
        // den Knöpfen, und eine leere Liste wirkt nach unten gerutscht.
        TabView(selection: $tab) {
            Tab("Entwürfe", systemImage: "square.and.pencil", value: AppTab.drafts) {
                NavigationStack {
                    DraftListView(filter: .inProgress, handlesNewDraftRequests: true)
                        .toolbarTitleDisplayMode(.inlineLarge)
                }
                .modifier(accessoryClearance)
            }
            // „Geplant & Live“ steckt jetzt im Plan (Segment „Live“) – so bleibt's bei fünf Tabs inkl. Suche.
            Tab("Plan", systemImage: "calendar", value: AppTab.plan) {
                NavigationStack {
                    PlanView()
                }
                .modifier(accessoryClearance)
            }
            Tab("Stil", systemImage: "wand.and.sparkles", value: AppTab.style) {
                NavigationStack { StyleView().toolbarTitleDisplayMode(.inlineLarge) }
                    .modifier(accessoryClearance)
            }
            Tab("Einstellungen", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack { SettingsView().toolbarTitleDisplayMode(.inlineLarge) }
                    .modifier(accessoryClearance)
            }
            Tab(value: AppTab.search, role: .search) {
                NavigationStack {
                    DraftListView(filter: .all, isSearchable: true)
                        .toolbarTitleDisplayMode(.inlineLarge)
                }
                .modifier(accessoryClearance)
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // Im offenen Entwurf ausgeblendet (wie die Tab-Leiste, siehe `DraftDetailView`) – dort zeigt der Entwurf
        // den laufenden Schritt selbst an.
        .modifier(PipelineAccessoryModifier(isEnabled: rootSelection.inspectorDraftID == nil) {
            tab = .drafts
            app.requestNewDraft()
        })
        .onChange(of: app.pendingNewDraft) {
            if app.pendingNewDraft { tab = .drafts }
        }
        .onAppear {
            // Nach dem Wechsel aus der Split-Ansicht (z. B. Duo zugeklappt): ein offener Entwurf öffnet sich
            // im Tab „Entwürfe“ wieder, sonst gilt der zuletzt gezeigte Bereich.
            if rootSelection.openDraftID != nil {
                tab = .drafts
            } else if let area = rootSelection.area.flatMap(SidebarSection.init(rawValue:)) {
                tab = Self.tab(for: area)
            }
        }
        .onChange(of: rootSelection.settingsRequest) { tab = .settings }
        .onChange(of: tab) { _, new in
            if let area = Self.area(for: new) { rootSelection.area = area.rawValue }
        }
        .onChange(of: quickCapture.createdDraftID) { _, id in
            // Eingesprochener Gedanke → Plan-Tab; `PlanView` schaltet auf „Ideen“ und hebt ihn hervor.
            if id != nil { tab = .plan }
        }
    }
}

/// Duo zugeklappt: Dort steht die Tab-Leiste seitlich, und das System rechnet die Kapsel „Neuer Gedanke“
/// nicht in den unteren Sicherheitsbereich ein – Kalender und Einstellungen liefen sonst unter ihr durch.
/// Fehlt der Kapsel ihr Platz (unterer Rand nur Home-Indikator), schafft dieser Modifier ihn.
private struct AccessoryClearance: ViewModifier {
    let isEnabled: Bool
    @State private var systemBottomInset: CGFloat = 100

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.bottom, isEnabled && systemBottomInset < 50 ? 64 : 0)
            // Dichter Text (Kalender, Formulare) soll unter Kapsel und Tab-Leiste nicht durchscheinen.
            .scrollEdgeEffectStyle(.hard, for: .bottom)
            // Außen gemessen – also der Rand, den das System vorgibt, ohne den eigenen Ausgleich.
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { systemBottomInset = $0 }
    }
}

/// „Neuer Gedanke“ bzw. laufender Schritt über der Tab-Leiste. Ausblenden geht erst ab iOS 26.1.
private struct PipelineAccessoryModifier: ViewModifier {
    let isEnabled: Bool
    let onNewDraft: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: isEnabled) { PipelineAccessory(onNewDraft: onNewDraft) }
        } else {
            content.tabViewBottomAccessory { PipelineAccessory(onNewDraft: onNewDraft) }
        }
    }
}

/// Inhalt der Kapsel über der Tab-Leiste: laufender Schritt mit Stopp – sonst „Neuer Gedanke“.
private struct PipelineAccessory: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let onNewDraft: () -> Void
    /// Hält den zuletzt laufenden Schritt fest – `activePipeline` ist beim Ende schon `nil`,
    /// die Fertig-Ansage braucht ihn aber noch.
    @State private var watched: DraftPipeline?

    var body: some View {
        Group {
            if let pipeline = app.activePipeline {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(pipeline.progressText.isEmpty ? "Schreibt gerade…" : pipeline.progressText)
                        .font(.subheadline)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    Spacer(minLength: 4)
                    Button {
                        Announcer.stop(pipeline)
                    } label: {
                        Image(systemName: "stop.fill")
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Schreiben stoppen")
                }
                .padding(.leading, 16)
                .padding(.trailing, 6)
            } else {
                Button(action: onNewDraft) {
                    Label("Neuer Gedanke", systemImage: "plus.bubble")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .accessibilityHint("Legt einen neuen Post an")
            }
        }
        .onChange(of: app.activePipeline.map(ObjectIdentifier.init), initial: true) {
            if let pipeline = app.activePipeline { watched = pipeline }
        }
        .announcesProgress(of: watched)
    }
}
#endif
