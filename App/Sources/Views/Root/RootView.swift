import SwiftUI
import SwiftData

/// Wurzel: iPhone → Tabs, iPad/Mac → dreispaltige Split-Ansicht. Zeigt beim ersten Start das Onboarding.
struct RootView: View {
    @Environment(AppModel.self) private var app
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @State private var showOnboarding = false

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
        .task {
            await app.bootstrap()
            if !app.isOnboarded { showOnboarding = true }
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingView()
                .interactiveDismissDisabled()
        }
    }
}

/// Bereiche der Seitenleiste.
enum SidebarSection: String, Hashable, CaseIterable, Identifiable {
    case drafts, scheduled, published, style, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .drafts: "Entwürfe"
        case .scheduled: "Geplant"
        case .published: "Veröffentlicht"
        case .style: "Stil"
        case .settings: "Einstellungen"
        }
    }

    var symbol: String {
        switch self {
        case .drafts: "square.and.pencil"
        case .scheduled: "calendar.badge.clock"
        case .published: "checkmark.seal"
        case .style: "wand.and.sparkles"
        case .settings: "gearshape"
        }
    }

    var filter: DraftFilter? {
        switch self {
        case .drafts: .inProgress
        case .scheduled: .scheduled
        case .published: .published
        case .style, .settings: nil
        }
    }

    /// Auf dem Mac gibt's Einstellungen im App-Menü (⌘,).
    static var visible: [SidebarSection] {
        #if os(macOS)
        return [.drafts, .scheduled, .published, .style]
        #else
        return allCases
        #endif
    }
}

/// iPad & Mac: Seitenleiste · Liste · Entwurf (+ Inspector im Entwurf).
struct SplitRootView: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \Draft.updatedAt, order: .reverse) private var drafts: [Draft]
    @State private var section: SidebarSection? = .drafts
    @State private var selectedDraftID: UUID?

    private var selectedDraft: Draft? {
        guard let selectedDraftID else { return nil }
        return drafts.first { $0.id == selectedDraftID }
    }

    var body: some View {
        NavigationSplitView {
            List(SidebarSection.visible, selection: $section) { item in
                Label(item.title, systemImage: item.symbol)
                    .tag(item)
            }
            .navigationTitle("Kopfstimme")
            #if os(macOS)
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            #endif
        } content: {
            Group {
                switch section {
                case .drafts, .scheduled, .published:
                    DraftListView(filter: section?.filter ?? .inProgress,
                                  selection: $selectedDraftID,
                                  handlesNewDraftRequests: true,
                                  isSearchable: true)
                case .style:
                    StyleView()
                case .settings:
                    SettingsView()
                case nil:
                    ContentUnavailableView("Wähl links einen Bereich", systemImage: "sidebar.left")
                }
            }
            .navigationSplitViewColumnWidth(min: 280, ideal: 340)
        } detail: {
            if let draft = selectedDraft {
                NavigationStack {
                    DraftDetailView(draft: draft)
                }
                .id(draft.id)
            } else {
                ContentUnavailableView {
                    Label("Kein Entwurf ausgewählt", systemImage: "doc.text")
                } description: {
                    Text("Wähl einen Entwurf aus oder fang mit ⌘N einen neuen an.")
                }
            }
        }
        .onChange(of: app.pendingNewDraft) {
            if app.pendingNewDraft, section?.filter == nil || section == .scheduled || section == .published {
                section = .drafts
            }
        }
    }
}

#if os(iOS)
/// iPhone: Tabs mit Suche, minimierender Tab-Leiste und Status-Kapsel.
struct PhoneRootView: View {
    enum AppTab: Hashable { case drafts, live, style, settings, search }

    @Environment(AppModel.self) private var app
    @State private var tab: AppTab = .drafts

    var body: some View {
        TabView(selection: $tab) {
            Tab("Entwürfe", systemImage: "square.and.pencil", value: AppTab.drafts) {
                NavigationStack {
                    DraftListView(filter: .inProgress, handlesNewDraftRequests: true)
                }
            }
            Tab("Geplant & Live", systemImage: "calendar", value: AppTab.live) {
                NavigationStack {
                    DraftListView(filter: .live)
                }
            }
            Tab("Stil", systemImage: "wand.and.sparkles", value: AppTab.style) {
                NavigationStack { StyleView() }
            }
            Tab("Einstellungen", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack { SettingsView() }
            }
            Tab(value: AppTab.search, role: .search) {
                NavigationStack {
                    DraftListView(filter: .all, isSearchable: true)
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory {
            PipelineAccessory {
                tab = .drafts
                app.requestNewDraft()
            }
        }
        .onChange(of: app.pendingNewDraft) {
            if app.pendingNewDraft { tab = .drafts }
        }
    }
}

/// Inhalt der Kapsel über der Tab-Leiste: laufender Schritt mit Stopp – sonst „Neuer Gedanke“.
private struct PipelineAccessory: View {
    @Environment(AppModel.self) private var app
    let onNewDraft: () -> Void

    var body: some View {
        if let pipeline = app.activePipeline {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(pipeline.progressText.isEmpty ? "Schreibt gerade…" : pipeline.progressText)
                    .font(.subheadline)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    pipeline.cancel()
                } label: {
                    Image(systemName: "stop.fill")
                }
                .accessibilityLabel("Stopp")
            }
            .padding(.horizontal, 16)
        } else {
            Button(action: onNewDraft) {
                Label("Neuer Gedanke", systemImage: "plus.bubble")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
            }
            .accessibilityHint("Legt einen neuen Post an")
        }
    }
}
#endif
