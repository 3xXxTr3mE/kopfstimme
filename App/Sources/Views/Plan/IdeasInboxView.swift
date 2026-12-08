import SwiftUI
import SwiftData

/// Ideen-Inbox: Gedanken schnell festhalten (tippen oder einsprechen), später ausarbeiten oder einplanen.
/// Mit `selection` für die Split-Ansicht, ohne für den NavigationStack auf dem iPhone.
struct IdeasInboxView: View {
    var selection: Binding<UUID?>? = nil
    /// Kurz hervorgehobene Idee (z. B. gerade per „Gedanke einsprechen“ angelegt) – wird angescrollt.
    var highlightedID: UUID? = nil

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \Draft.createdAt, order: .reverse) private var allDrafts: [Draft]
    @State private var newIdea = ""
    @State private var planningDraft: Draft?
    @State private var pushedDraft: Draft?
    @FocusState private var captureFocused: Bool
    @State private var isDictating = false
    /// Idee, die gerade an einen Entwurf angehängt wird.
    @State private var attachingIdea: Draft?

    private var ideas: [Draft] {
        allDrafts.filter(\.isIdea)
    }

    var body: some View {
        Group {
            if let selection {
                List(selection: selection) {
                    captureSection
                    ideasSection(tagged: true)
                }
            } else {
                ScrollViewReader { proxy in
                    List {
                        captureSection
                        ideasSection(tagged: false)
                    }
                    .task(id: highlightedID) {
                        guard let highlightedID else { return }
                        // Kurz warten, bis @Query die frisch gespeicherte Idee geliefert hat.
                        try? await Task.sleep(for: .milliseconds(200))
                        guard !Task.isCancelled else { return }
                        withAnimation { proxy.scrollTo(highlightedID, anchor: .center) }
                    }
                }
                .navigationDestination(item: $pushedDraft) { draft in
                    DraftDetailView(draft: draft)
                }
            }
        }
        .navigationTitle("Ideen")
        .sheet(item: $planningDraft) { draft in
            PlanDateSheet(title: draft.displayTitle, initialDate: draft.plannedDate) { date in
                draft.planAnnouncing(on: date)
            }
            .measuresDisplayFold()
        }
        .sheet(item: $attachingIdea) { idea in
            AttachToDraftSheet(idea: idea) { target in
                attach(idea, to: target)
            }
            .measuresDisplayFold()
        }
        .focusedSceneValue(\.ideaActions, IdeaActions(
            newIdea: { captureFocused = true },
            dictate: { isDictating = true }
        ))
    }

    // MARK: Erfassen

    private var captureSection: some View {
        Section {
            HStack(spacing: 10) {
                // Kurzer Platzhalter: Der lange wurde auf dem iPad abgeschnitten. Einzeilig, damit ↩ speichert.
                TextField("Neue Idee", text: $newIdea, prompt: Text("Neue Idee…"))
                    .labelsHidden()
                    .focused($captureFocused)
                    .submitLabel(.done)
                    .onSubmit(addFromField)
                Button(action: addFromField) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                }
                .buttonStyle(.borderless)
                .disabled(newIdea.trimmed.isEmpty)
                .accessibilityLabel("Idee speichern")
            }
            VoiceCaptureButton(title: "Einsprechen", isPresented: $isDictating) { transcript in
                addIdea(transcript, spoken: true)
            }
        } footer: {
            Text("Ein Satz reicht. Ausarbeiten kannst du später.")
        }
    }

    // MARK: Liste

    @ViewBuilder
    private func ideasSection(tagged: Bool) -> some View {
        if ideas.isEmpty {
            Section {
                ContentUnavailableView {
                    Label("Noch keine Ideen", systemImage: Phase.idea.symbol)
                } description: {
                    Text("Schreib oder sprich oben rein, was dir einfällt – hier sammelt sich alles, bis du Zeit dafür hast.")
                }
                .listRowBackground(Color.clear)
            }
        } else {
            Section("\(ideas.count) \(ideas.count == 1 ? "Idee" : "Ideen")") {
                ForEach(ideas) { draft in
                    row(for: draft, tagged: tagged)
                }
            }
        }
    }

    @ViewBuilder
    private func row(for draft: Draft, tagged: Bool) -> some View {
        let dragID = draft.id.uuidString
        Group {
            if tagged {
                IdeaRow(draft: draft)
            } else {
                Button {
                    pushedDraft = draft
                } label: {
                    IdeaRow(draft: draft)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .draggable(dragID)
        .listRowBackground(highlightedID == draft.id ? Color.accentColor.opacity(0.18) : nil)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                elaborate(draft)
            } label: {
                Label("Ausarbeiten", systemImage: "arrow.right.circle")
            }
            .tint(Color.accentColor)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                delete(draft)
            } label: {
                Label("Löschen", systemImage: "trash")
            }
            Button {
                planningDraft = draft
            } label: {
                Label("Einplanen", systemImage: "calendar.badge.plus")
            }
            .tint(PlanEntry.Kind.planned.tint)
            Button {
                attachingIdea = draft
            } label: {
                Label("An Entwurf anhängen", systemImage: "arrow.turn.down.right")
            }
            .tint(.indigo)
        }
        .contextMenu {
            Button("Ausarbeiten", systemImage: "arrow.right.circle") { elaborate(draft) }
            Button("An Entwurf anhängen…", systemImage: "arrow.turn.down.right") { attachingIdea = draft }
            Button("Einplanen", systemImage: "calendar.badge.plus") { planningDraft = draft }
            if draft.plannedDate != nil {
                Button("Termin entfernen", systemImage: "calendar.badge.minus") { draft.planAnnouncing(on: nil) }
            }
            Divider()
            Button("Löschen", systemImage: "trash", role: .destructive) { delete(draft) }
        }
        .tag(draft.id)
        .id(draft.id)
    }

    // MARK: Aktionen

    private func addFromField() {
        addIdea(newIdea)
        newIdea = ""
        captureFocused = true
    }

    private func addIdea(_ text: String, spoken: Bool = false) {
        guard let full = text.trimmed.nonEmpty else { return }
        // Lange Diktate nicht komplett ins Thema: kurzes Thema, der volle Text in die Stichpunkte.
        let draft = spoken ? Draft.idea(fromTranscript: full) : Draft(phase: .idea, topic: full)
        context.insert(draft)
        Announcer.announce("Idee gespeichert: \(draft.topic)")
    }

    /// Aus der Idee wird ein Briefing – und es geht direkt auf.
    private func elaborate(_ draft: Draft) {
        draft.phase = .briefing
        draft.updatedAt = .now
        if let selection {
            selection.wrappedValue = draft.id
        } else {
            pushedDraft = draft
        }
    }

    /// Gedanken, Notizen, Links und Fotos der Idee wandern in den Entwurf; die Idee verschwindet danach.
    /// Zwei getrennte Speichervorgänge: erst das Übernehmen (Anhänge sind dann Kopien am Ziel), dann das Löschen –
    /// so kann ein anderes Gerät beim iCloud-Abgleich nie per Cascade Anhänge mitlöschen.
    private func attach(_ idea: Draft, to target: Draft) {
        if selection?.wrappedValue == idea.id { selection?.wrappedValue = nil }
        Task {
            // Erst eine laufende Pipeline der Idee beenden, dann übernehmen – sonst schriebe sie hinterher hinein.
            await app.discardPipeline(for: idea.id)
            guard idea.modelContext != nil, !idea.isDeleted,
                  target.modelContext != nil, !target.isDeleted else { return }
            target.absorb(idea)
            do {
                try context.save()
            } catch {
                // Übernahme nicht gespeichert → Idee auf keinen Fall löschen.
                Announcer.announce("Anhängen hat nicht geklappt – die Idee bleibt erhalten.")
                return
            }
            context.delete(idea)
            try? context.save()
            Announcer.announce("Angehängt an „\(target.listTitle)“")
        }
    }

    private func delete(_ draft: Draft) {
        if selection?.wrappedValue == draft.id { selection?.wrappedValue = nil }
        Task {
            await app.discardPipeline(for: draft.id)
            guard draft.modelContext != nil, !draft.isDeleted else { return }
            let draftID = draft.id
            context.delete(draft)
            DraftHistoryStore.shared.remove(draftID: draftID)
            SocialTeaserStore.remove(for: draftID)
        }
    }
}

/// Eine Idee: Text, wann sie kam und ggf. der vorgemerkte Tag.
struct IdeaRow: View {
    let draft: Draft
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let metaLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: Phase.idea.symbol)
                .foregroundStyle(Phase.idea.tint)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(draft.listTitle)
                    .font(.body)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 8 : 3)
                metaLayout {
                    Text(draft.createdAt, format: .relative(presentation: .named, unitsStyle: .wide))
                    if let planned = draft.plannedDate {
                        Label {
                            Text(PlanCalendar.shortDay(planned))
                                .foregroundStyle(.primary)
                        } icon: {
                            Image(systemName: "calendar")
                                .foregroundStyle(PlanEntry.Kind.planned.tint)
                        }
                            .accessibilityLabel("Vorgemerkt für \(PlanCalendar.dayTitle(planned))")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}
