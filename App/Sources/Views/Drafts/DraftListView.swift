import SwiftUI
import SwiftData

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

    private var drafts: [Draft] {
        let query = searchText.trimmed.lowercased()
        return allDrafts.filter { draft in
            guard filter.includes(draft.phase) else { return false }
            guard !query.isEmpty else { return true }
            return draft.displayTitle.lowercased().contains(query)
                || draft.topic.lowercased().contains(query)
                || draft.markdown.lowercased().contains(query)
                || draft.tagsText.lowercased().contains(query)
        }
    }

    var body: some View {
        Group {
            if let selection {
                splitList(selection: selection)
            } else {
                stackList
            }
        }
        .overlay {
            if drafts.isEmpty { emptyState }
        }
        .navigationTitle(filter.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    createDraft()
                } label: {
                    Label("Neuer Post", systemImage: "square.and.pencil")
                }
            }
        }
        .modifier(SearchModifier(isEnabled: isSearchable, text: $searchText))
        .onChange(of: app.pendingNewDraft, initial: true) {
            guard handlesNewDraftRequests, app.pendingNewDraft else { return }
            app.pendingNewDraft = false
            createDraft()
        }
    }

    private func splitList(selection: Binding<UUID?>) -> some View {
        List(selection: selection) {
            ForEach(drafts) { draft in
                DraftRow(draft: draft).tag(draft.id)
            }
            .onDelete(perform: delete)
        }
    }

    private var stackList: some View {
        List {
            ForEach(drafts) { draft in
                NavigationLink(value: draft) {
                    DraftRow(draft: draft)
                }
            }
            .onDelete(perform: delete)
        }
        .navigationDestination(for: Draft.self) { draft in
            DraftDetailView(draft: draft)
        }
        .navigationDestination(item: $pushedDraft) { draft in
            DraftDetailView(draft: draft)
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
            }
        } else {
            ContentUnavailableView("Hier ist noch nichts",
                                   systemImage: "calendar",
                                   description: Text("Geplante und veröffentlichte Posts landen hier."))
        }
    }

    private func createDraft() {
        let draft = Draft()
        context.insert(draft)
        if let selection {
            selection.wrappedValue = draft.id
        } else {
            pushedDraft = draft
        }
    }

    private func delete(at offsets: IndexSet) {
        let current = drafts
        let doomed = offsets.filter { current.indices.contains($0) }.map { current[$0] }
        for draft in doomed where selection?.wrappedValue == draft.id {
            selection?.wrappedValue = nil
        }
        // Erst laufende Schritte abbrechen und abwarten – sonst schreibt eine Task in ein gelöschtes Objekt.
        Task {
            for draft in doomed {
                await app.discardPipeline(for: draft.id)
                guard draft.modelContext != nil, !draft.isDeleted else { continue }
                context.delete(draft)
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
            content.searchable(text: $text, prompt: "Entwürfe durchsuchen")
        } else {
            content
        }
    }
}

/// Eine Zeile: Vorschaubild, Titel, Phase und relatives Datum.
struct DraftRow: View {
    let draft: Draft

    var body: some View {
        HStack(spacing: 12) {
            if let image = draft.firstImage {
                AttachmentThumb(attachment: image, size: 48)
            } else {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(draft.phase.tint.opacity(0.12))
                    .frame(width: 48, height: 48)
                    .overlay {
                        Image(systemName: draft.mood.symbol)
                            .foregroundStyle(draft.phase.tint)
                    }
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(draft.displayTitle)
                    .font(.headline)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    PhaseBadge(phase: draft.phase)
                    Text(draft.updatedAt, format: .relative(presentation: .named, unitsStyle: .wide))
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
        }
        .padding(.vertical, 4)
    }
}
