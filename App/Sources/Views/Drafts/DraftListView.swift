import SwiftUI
import SwiftData
import KopfstimmeKit

/// Welche Entwürfe eine Liste zeigt.
enum DraftFilter: String, Hashable, CaseIterable, Identifiable {
    case inProgress, scheduled, published, live, all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .inProgress: "Entwürfe"
        case .scheduled: "Geplant"
        case .published: "Veröffentlicht"
        case .live: "Geplant & Live"
        case .all: "Suche"
        }
    }

    func includes(_ phase: Phase) -> Bool {
        switch self {
        // Ideen leben in der Ideen-Inbox, nicht zwischen den Entwürfen.
        case .inProgress: phase != .idea && !phase.isLiveOrScheduled
        case .scheduled: phase == .scheduled
        case .published: phase == .published
        case .live: phase.isLiveOrScheduled
        case .all: true
        }
    }
}

/// Liste der Entwürfe. Mit `selection` für die Split-Ansicht, ohne für den NavigationStack auf dem iPhone.
struct DraftListView: View {
    let filter: DraftFilter
    var selection: Binding<UUID?>?
    /// Löst „Neuer Post“-Anfragen aus Menü/Kapsel ein.
    var handlesNewDraftRequests = false
    var isSearchable = false

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \Draft.updatedAt, order: .reverse) private var allDrafts: [Draft]
    @State private var searchText = ""
    @State private var pushedDraft: Draft?
    /// Frisch angelegter Entwurf, zu dem die Split-Liste nach dem Einfügen scrollt.
    @State private var scrollTarget: UUID?
    /// Erzwingt einen frischen Aufbau der Mac-Liste nach „Neuer Post“ (siehe `createDraft`).
    @State private var listGeneration = 0
    @Environment(RootSelection.self) private var rootSelection
    /// „Aus Vorlage …“ offen.
    @State private var picksTemplate = false

    /// Gefilterte Liste – pro `body` nur einmal berechnen (bei aktiver Suche wird sonst aller Text doppelt kleingeschrieben).
    private func filteredDrafts() -> [Draft] {
        let query = searchText.trimmed.lowercased()
        return allDrafts.filter { draft in
            guard filter.includes(draft.phase) else { return false }
            guard !query.isEmpty else { return true }
            return draft.listTitle.lowercased().contains(query)
                || draft.topic.lowercased().contains(query)
                || draft.thoughts.lowercased().contains(query)
                || draft.markdown.lowercased().contains(query)
                || draft.tagsText.lowercased().contains(query)
        }
    }

    var body: some View {
        let drafts = filteredDrafts()
        Group {
            if let selection {
                splitList(drafts, selection: selection)
            } else {
                stackList(drafts)
            }
        }
        .overlay {
            if drafts.isEmpty { emptyState.centeredClearOfFold() }
        }
        .navigationTitle(filter.title)
        // Herunterziehen: Status aus WordPress abgleichen (direkt dort veröffentlicht/geplant?).
        .refreshable { await app.syncRemoteStatus(in: context, force: true) }
        .toolbar {
            // Nur bei den Entwürfen – in „Geplant“/„Veröffentlicht“ landete ein neuer Post ohnehin nicht.
            if filter == .inProgress {
                ToolbarItem(placement: .primaryAction) {
                    // Tippen = leerer Post, gedrückt halten bzw. Pfeil = aus Vorlage.
                    Menu {
                        Button("Leerer Post", systemImage: "square.and.pencil") { createDraft() }
                        Button("Aus Vorlage …", systemImage: "doc.on.doc") { picksTemplate = true }
                    } label: {
                        Label("Neuer Post", systemImage: "square.and.pencil")
                    } primaryAction: {
                        createDraft()
                    }
                    .help("Neuer Post (⌘N) – gedrückt halten für Vorlagen")
                }
            }
        }
        .modifier(SearchModifier(isEnabled: isSearchable, text: $searchText))
        .sheet(isPresented: $picksTemplate) {
            TemplatePickerSheet { createDraft(template: $0) }
        }
        .onChange(of: app.pendingNewDraft, initial: true) {
            guard handlesNewDraftRequests, app.pendingNewDraft else { return }
            app.pendingNewDraft = false
            createDraft()
        }
        // Liegengelassene leere „Neuer Post“-Entwürfe aufräumen, sobald sie nicht mehr offen sind –
        // sonst sammeln sie sich per iCloud auf allen Geräten.
        .onChange(of: selection?.wrappedValue) { old, _ in
            guard handlesNewDraftRequests, let old else { return }
            removeUntouchedDrafts(keeping: selection?.wrappedValue, only: old)
        }
        .onChange(of: pushedDraft?.id) { old, _ in
            guard handlesNewDraftRequests, selection == nil, let old else { return }
            removeUntouchedDrafts(keeping: pushedDraft?.id, only: old)
        }
        .onAppear {
            // Pauschal nur Liegengebliebenes: Ein frischer leerer Entwurf kann gerade in einem anderen Tab
            // oder per iCloud auf einem anderen Gerät offen sein.
            guard handlesNewDraftRequests, selection == nil, pushedDraft == nil else { return }
            removeUntouchedDrafts(keeping: nil, only: nil, olderThan: 10 * 60)
        }
    }

    private func splitList(_ drafts: [Draft], selection: Binding<UUID?>) -> some View {
        ScrollViewReader { proxy in
            List(selection: selection) {
                storageSection
                ForEach(drafts) { draft in
                    DraftRow(draft: draft)
                        .tag(draft.id)
                        .id(draft.id)
                }
                .onDelete { delete(at: $0, in: drafts) }
            }
            .id(listGeneration)
            .onChange(of: scrollTarget) { _, target in
                guard let target else { return }
                proxy.scrollTo(target, anchor: .top)
                scrollTarget = nil
            }
        }
    }

    private func stackList(_ drafts: [Draft]) -> some View {
        List {
            storageSection
            ForEach(drafts) { draft in
                // Über `pushedDraft` statt `NavigationLink(value:)`: So weiß die App, welcher Entwurf offen ist,
                // und öffnet ihn nach dem Auf-/Zuklappen des Duo in der anderen Ansicht wieder.
                Button {
                    pushedDraft = draft
                } label: {
                    HStack(spacing: 8) {
                        DraftRow(draft: draft)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .onDelete { delete(at: $0, in: drafts) }
        }
        .navigationDestination(item: $pushedDraft) { draft in
            DraftDetailView(draft: draft)
        }
        .onAppear {
            if DemoData.opensDraft, pushedDraft == nil, filter == .inProgress {
                pushedDraft = allDrafts.first { DemoData.isOpenTarget($0) }
            }
            // Aus der Split-Ansicht kommend (Duo zugeklappt): den dort offenen Entwurf wieder öffnen.
            if handlesNewDraftRequests, pushedDraft == nil, let id = rootSelection.openDraftID {
                pushedDraft = allDrafts.first { $0.id == id }
            }
        }
        .onChange(of: pushedDraft?.id) { _, new in
            if handlesNewDraftRequests { rootSelection.openDraftID = new }
        }
    }

    @ViewBuilder
    private var storageSection: some View {
        if app.storageMode.bannerText != nil || app.backgroundIssue != nil {
            Section {
                StorageBanner()
                if let issue = app.backgroundIssue {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Label {
                            Text(issue).foregroundStyle(.primary)
                        } icon: {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                        }
                        .font(.footnote)
                        Spacer(minLength: 0)
                        Button {
                            app.dismissBackgroundIssue()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.footnote.weight(.semibold))
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Hinweis ausblenden")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !searchText.trimmed.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else if filter == .inProgress || filter == .all {
            ContentUnavailableView {
                Label("Was geht dir durch den Kopf?", systemImage: "brain.head.profile")
            } description: {
                Text("Ein paar Stichpunkte reichen – den Rest schreiben wir zusammen.")
            } actions: {
                Button("Neuer Post") { createDraft() }
                    .buttonStyle(.borderedProminent)
                Button("Aus Vorlage …") { picksTemplate = true }
            }
        } else {
            ContentUnavailableView("Hier ist noch nichts",
                                   systemImage: "calendar",
                                   description: Text("Geplante und veröffentlichte Posts landen hier."))
        }
    }

    private func createDraft(template: BriefingTemplate? = nil) {
        let draft = Draft()
        if let template { draft.apply(template: template) }
        context.insert(draft)
        if let selection {
            // Auswahl erst einen Lauf nach dem Einfügen: In derselben Transaktion zeichnete die Mac-Liste die neue
            // Zeile nur gut 20 pt hoch und oben abgeschnitten.
            let id = draft.id
            // macOS: Eine oben eingefügte Zeile behielt in der Liste die geschätzte Standardhöhe (gut 20 pt,
            // oben abgeschnitten). Deshalb nach dem Einfügen die Liste einmal frisch aufbauen, dann auswählen.
            Task { @MainActor in
                for _ in 0..<20 where !allDrafts.contains(where: { $0.id == id }) {
                    try? await Task.sleep(for: .milliseconds(25))
                }
                #if os(macOS)
                listGeneration += 1
                #endif
                selection.wrappedValue = id
                scrollTarget = id
            }
        } else {
            pushedDraft = draft
        }
    }

    /// Löscht unberührte leere Briefings (nicht den gerade offenen). `only`: nur diesen einen prüfen.
    /// `olderThan`: nur Entwürfe, die mindestens so viele Sekunden alt sind.
    private func removeUntouchedDrafts(keeping openID: UUID?, only candidateID: UUID?, olderThan age: TimeInterval = 0) {
        let cutoff = Date.now.addingTimeInterval(-age)
        let candidates = allDrafts.filter { draft in
            draft.id != openID
                && draft.createdAt <= cutoff
                && (candidateID == nil || draft.id == candidateID)
                && draft.isUntouchedEmpty
                && app.activePipeline?.draft.id != draft.id
        }
        guard !candidates.isEmpty else { return }
        Task {
            for draft in candidates {
                await app.discardPipeline(for: draft.id)
                guard draft.modelContext != nil, !draft.isDeleted, draft.isUntouchedEmpty else { continue }
                let draftID = draft.id
                context.delete(draft)
                DraftHistoryStore.shared.remove(draftID: draftID)
                SocialTeaserStore.remove(for: draftID)
            }
        }
    }

    private func delete(at offsets: IndexSet, in current: [Draft]) {
        let doomed = offsets.filter { current.indices.contains($0) }.map { current[$0] }
        for draft in doomed where selection?.wrappedValue == draft.id {
            selection?.wrappedValue = nil
        }
        // Erst laufende Schritte abbrechen und abwarten – sonst schreibt eine Task in ein gelöschtes Objekt.
        Task {
            for draft in doomed {
                await app.discardPipeline(for: draft.id)
                guard draft.modelContext != nil, !draft.isDeleted else { continue }
                let draftID = draft.id
                context.delete(draft)
                DraftHistoryStore.shared.remove(draftID: draftID)
                SocialTeaserStore.remove(for: draftID)
            }
        }
    }
}

/// `.searchable` nur, wenn gewünscht (Such-Tab auf dem iPhone, Listen auf iPad/Mac).
private struct SearchModifier: ViewModifier {
    let isEnabled: Bool
    @Binding var text: String

    func body(content: Content) -> some View {
        if isEnabled {
            #if os(macOS)
            // Über der Liste statt rechts in der Symbolleiste des Entwurfs – die Suche gehört zur Liste.
            content.searchable(text: $text, placement: .sidebar, prompt: "Entwürfe durchsuchen")
            #else
            content.searchable(text: $text, prompt: "Entwürfe durchsuchen")
            #endif
        } else {
            content
        }
    }
}

extension Draft {
    /// Titel für Listen und Fenster: Titel, sonst Thema, sonst der Anfang der Gedanken („Kopf ausleeren“).
    var listTitle: String {
        if title.nonEmpty != nil || topic.nonEmpty != nil { return displayTitle }
        if let start = Draft.topic(from: thoughts).nonEmpty { return start }
        return displayTitle
    }

    /// Frisch per „Neuer Post“ angelegt und nie angefasst – darf weg.
    var isUntouchedEmpty: Bool {
        phase == .briefing
            && topic.trimmed.isEmpty && notes.trimmed.isEmpty && personalMoment.trimmed.isEmpty
            && thoughts.trimmed.isEmpty
            && linksText.trimmed.isEmpty && markdown.trimmed.isEmpty && title.trimmed.isEmpty
            && outlineData == nil && wpPostID == nil && plannedDate == nil
            && (attachments ?? []).isEmpty
    }
}

/// Eine Zeile: ggf. Foto, Titel, Phase und das passende Datum (zuletzt geändert, geplant für, erschienen am).
struct DraftRow: View {
    let draft: Draft
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        // Bei Bedienungshilfen-Größen untereinander statt nebeneinander – sonst bleibt für den Titel kaum Platz.
        let rowLayout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        let metaLayout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                 : AnyLayout(HStackLayout(spacing: 8))
        rowLayout {
            // Nur ein echtes Foto als Vorschau – ein Platzhaltersymbol trug keine Information.
            if let image = draft.firstImage {
                AttachmentThumb(attachment: image, size: 44)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(draft.listTitle)
                    .font(.headline)
                    .lineLimit(isLarge ? 6 : 2)
                metaLayout {
                    PhaseBadge(phase: draft.phase)
                    dateText
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(isLarge ? nil : 1)
                }
                if let planned = draft.plannedDate, !draft.phase.isLiveOrScheduled {
                    Label {
                        Text("Vorgemerkt: \(planned.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))")
                    } icon: {
                        Image(systemName: "calendar")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        // Mindesthöhe: Eine frisch eingefügte Zeile darf nie als schmaler Streifen erscheinen.
        .frame(minHeight: 44)
        // Eine Zeile = ein VoiceOver-Element: „Titel, Phase: …, vor 2 Stunden“.
        .accessibilityElement(children: .combine)
    }

    /// Geplant: wann er erscheint. Veröffentlicht: wann er erschienen ist. Sonst: zuletzt geändert.
    @ViewBuilder
    private var dateText: some View {
        switch draft.phase {
        case .scheduled:
            if let date = draft.scheduledAt {
                Text("Erscheint \(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))")
            } else {
                Text("Geplant")
            }
        case .published:
            if let date = draft.scheduledAt {
                Text("Erschienen \(date.formatted(.dateTime.day().month(.abbreviated).year()))")
            } else {
                Text(draft.updatedAt, format: .relative(presentation: .named, unitsStyle: .wide))
            }
        default:
            Text(draft.updatedAt, format: .relative(presentation: .named, unitsStyle: .wide))
        }
    }
}
