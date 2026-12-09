import SwiftUI
import SwiftData
import KopfstimmeKit

/// Die eine Liste „Texte“: Notizen, Entwürfe, Geplantes und Veröffentlichtes, gruppiert nach Reifestufe.
/// Mit `selection` als Seitenleiste (iPad, Mac, Duo aufgeklappt), ohne als Wurzel des NavigationStack (iPhone).
/// Auf dem iPhone zeigt sie auf Wunsch den Redaktionsplan an ihrer Stelle (Umschalter Liste ⇄ Kalender);
/// auf iPad und Mac belegt der Kalender die Detailspalte (siehe `SplitRootView`).
struct TextListView: View {
    var selection: Binding<UUID?>?
    /// iPhone: beim Start gleich in den zuletzt bearbeiteten Text (oder ein leeres Blatt) springen.
    var opensLastTextOnLaunch = false

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(RootSelection.self) private var rootSelection
    @Environment(QuickCaptureRouter.self) private var quickCapture
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \Draft.updatedAt, order: .reverse) private var allDrafts: [Draft]
    @State private var searchText = ""
    /// iPhone-Stapel: nur die ID – der Text selbst kommt am Ziel frisch aus `@Query` (siehe `DraftPushDestination`).
    /// Ein festgehaltenes `Draft` überlebte sein Löschen (z. B. per iCloud von einem anderen Gerät).
    @State private var pushedDraftID: UUID?
    /// Frisch angelegter Text, zu dem die Liste nach dem Einfügen scrollt.
    @State private var scrollTarget: UUID?
    /// Erzwingt einen frischen Aufbau der Mac-Liste nach „Neuer Text“ (siehe `createText`).
    @State private var listGeneration = 0
    @State private var picksTemplate = false
    @State private var planningDraft: Draft?
    @State private var attachingDraft: Draft?
    /// Kurz hervorgehobener Text (gerade per Schnellerfassung angelegt).
    @State private var highlightedID: UUID?
    /// „Online“ ist eingeklappt – Veröffentlichtes ist Archiv, nicht Arbeit.
    @SceneStorage("texts.showsOnline") private var showsOnline = false
    private let inbox = CommentInbox.shared

    /// Auf dem iPhone steht der Kalender an Stelle der Liste.
    private var showsCalendarHere: Bool { selection == nil && rootSelection.showsCalendar }

    var body: some View {
        Group {
            if showsCalendarHere {
                EditorialCalendarView(selection: pushSelection)
                    // Neben vier Knöpfen passt „Redaktionsplan“ nicht groß in die Zeile.
                    .toolbarTitleDisplayMode(.inline)
                    .background(Paper.ground)
            } else {
                list
                    .navigationTitle("Texte")
                    #if os(iOS)
                    // Großer Titel steht als Serifen-Zeile in der Liste (Papier-Look); oben bleibt Platz für den
                    // Umschalter Liste ⇄ Kalender. Der Zurück-Knopf im Text heißt trotzdem „Texte“.
                    .toolbarTitleDisplayMode(selection == nil ? .inline : .automatic)
                    #endif
                    .modifier(TextSearchModifier(text: $searchText))
            }
        }
        // Herunterziehen: Status aus WordPress abgleichen (direkt dort veröffentlicht/geplant?).
        .refreshable { await app.syncRemoteStatus(in: context, force: true) }
        .toolbar { toolbarContent }
        .sheet(isPresented: $picksTemplate) {
            TemplatePickerSheet { createText(template: $0) }
        }
        .sheet(item: $planningDraft) { draft in
            PlanDateSheet(title: draft.listTitle, initialDate: draft.plannedDate) { date in
                draft.planAnnouncing(on: date)
            }
            .measuresDisplayFold()
        }
        .sheet(item: $attachingDraft) { source in
            AttachToDraftSheet(idea: source) { target in
                attach(source, to: target)
            }
            .measuresDisplayFold()
        }
        // Nur im NavigationStack (iPhone) – in der Split-Ansicht wählt die Auswahl.
        .modifier(DraftPushDestination(isEnabled: selection == nil, item: $pushedDraftID))
        .task(id: app.wordpress == nil) { await inbox.refreshPendingCount(using: app) }
        .onChange(of: app.pendingNewDraft, initial: true) {
            guard app.pendingNewDraft else { return }
            app.pendingNewDraft = false
            createText()
        }
        // `initial`: Auch eine Erfassung, die kam, bevor die Liste stand. Verbraucht, damit sie beim nächsten
        // Erscheinen (oder in einem zweiten Fenster) nicht noch einmal aufgeht.
        .onChange(of: quickCapture.createdDraftID, initial: true) { _, id in
            guard let id else { return }
            quickCapture.consumeCreatedDraft()
            open(id: id, highlight: true)
            Announcer.announce("Gedanke gespeichert – er steht oben bei den Notizen.")
        }
        // Liegengelassene leere Blätter aufräumen, sobald sie nicht mehr offen sind – sonst sammeln sie sich
        // per iCloud auf allen Geräten.
        .onChange(of: selection?.wrappedValue) { old, new in
            if let old { removeUntouchedTexts(keeping: new, only: old) }
        }
        .onChange(of: pushedDraftID) { old, new in
            if selection == nil { rootSelection.openDraftID = new }
            if let old { removeUntouchedTexts(keeping: new, only: old) }
        }
        .onAppear(perform: appeared)
        .task(id: highlightedID) {
            guard highlightedID != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.6)) { highlightedID = nil }
        }
    }

    // MARK: Liste

    private var groups: [(Maturity, [Draft])] {
        let query = searchText.trimmed
        var byMaturity: [Maturity: [Draft]] = [:]
        for draft in allDrafts {
            if !query.isEmpty, !draft.matches(query) { continue }
            byMaturity[draft.maturity, default: []].append(draft)
        }
        // Arbeit zuerst: Notiz → In Arbeit → Bereit → Geplant; Online zum Schluss.
        return Maturity.allCases.compactMap { maturity in
            guard let drafts = byMaturity[maturity], !drafts.isEmpty else { return nil }
            if maturity == .scheduled {
                return (maturity, drafts.sorted { ($0.scheduledAt ?? $0.plannedDate ?? .distantFuture)
                    < ($1.scheduledAt ?? $1.plannedDate ?? .distantFuture) })
            }
            return (maturity, drafts)
        }
    }

    @ViewBuilder
    private var list: some View {
        let groups = groups
        Group {
            if let selection {
                ScrollViewReader { proxy in
                    List(selection: selection) {
                        listBody(groups, tagged: true)
                    }
                    .id(listGeneration)
                    .onChange(of: scrollTarget) { _, target in
                        guard let target else { return }
                        proxy.scrollTo(target, anchor: .top)
                        scrollTarget = nil
                    }
                }
            } else {
                ScrollViewReader { proxy in
                    List {
                        listBody(groups, tagged: false)
                    }
                    .onChange(of: scrollTarget) { _, target in
                        guard let target else { return }
                        withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(target, anchor: .center) }
                        scrollTarget = nil
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(selection == nil ? Paper.ground : Paper.margin)
        .overlay {
            if groups.isEmpty { emptyState.centeredClearOfFold() }
        }
    }

    /// iPhone: Zeilen als Papierkarten. In der Seitenleiste (iPad/Mac) bleibt die System-Auswahl sichtbar.
    private var usesCards: Bool { selection == nil }

    @ViewBuilder
    private func listBody(_ groups: [(Maturity, [Draft])], tagged: Bool) -> some View {
        #if os(iOS)
        if usesCards {
            Text("Texte")
                .font(Paper.largeTitle)
                .foregroundStyle(Paper.ink)
                .accessibilityAddTraits(.isHeader)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 0, trailing: 4))
                .listRowSeparator(.hidden)
        }
        #endif
        storageSection
        commentsHint
        ForEach(groups, id: \.0) { maturity, drafts in
            let isCollapsed = maturity == .online && !showsOnline && searchText.trimmed.isEmpty
            Section {
                if !isCollapsed {
                    ForEach(drafts) { draft in
                        row(for: draft, tagged: tagged, compact: maturity == .note)
                    }
                }
            } header: {
                sectionHeader(maturity, count: drafts.count, collapsible: maturity == .online)
            }
        }
    }

    private func sectionHeader(_ maturity: Maturity, count: Int, collapsible: Bool) -> some View {
        HStack(spacing: 6) {
            Text(maturity.label)
                .paperLabelStyle()
            Text("\(count)")
                .font(Paper.label)
                .foregroundStyle(Paper.inkSecondary)
                .monospacedDigit()
            if collapsible {
                Spacer(minLength: 8)
                Button {
                    withAnimation(reduceMotion ? nil : .snappy) { showsOnline.toggle() }
                } label: {
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Paper.accent)
                        .rotationEffect(.degrees(showsOnline || !searchText.trimmed.isEmpty ? 90 : 0))
                        .frame(minWidth: 44, minHeight: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showsOnline ? "Online einklappen" : "Online aufklappen")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// iOS: Die Auswahl selbst in Akzentfarbe füllen statt der Systemauswahl. Die wechselte je nach Fokus zwischen Tint
    /// und Grau, und bei hellen Akzenten (z. B. Graphit dunkel) stand weiße Schrift darauf – so passt `Paper.onAccent`
    /// immer. Mac: Systemauswahl (folgt aktiver/inaktiver Liste).
    /// Auswahl selbst in der Theme-Akzentfarbe zeichnen statt der Systemauswahl: Auf iOS wechselte die je nach Fokus
    /// zwischen Tint und Grau (bei hellen Akzenten mit weißer Schrift), auf dem Mac blieb sie immer im Asset-Braun.
    /// Dazu passt `Paper.onAccent` als Schrift (`TextRow`).
    @ViewBuilder
    private func rowBackground(for draft: Draft, tagged: Bool) -> some View {
        let base: Color? = highlightedID == draft.id ? Paper.inserted : (usesCards ? Paper.card : nil)
        ZStack {
            base ?? .clear
            if tagged, selection?.wrappedValue == draft.id {
                Paper.accent
                    .clipShape(.rect(cornerRadius: Self.selectionRadius, style: .continuous))
                    .padding(.horizontal, Self.selectionInset)
                    .padding(.vertical, 2)
            }
            #if os(macOS)
            if tagged { SidebarSelectionHighlightOff() }
            #endif
        }
    }

    #if os(macOS)
    private static let selectionRadius: CGFloat = 8
    private static let selectionInset: CGFloat = 10
    #else
    private static let selectionRadius: CGFloat = 14
    private static let selectionInset: CGFloat = 10
    #endif

    @ViewBuilder
    private func row(for draft: Draft, tagged: Bool, compact: Bool) -> some View {
        Group {
            if tagged {
                TextRow(draft: draft, compact: compact, isSelected: selection?.wrappedValue == draft.id)
            } else {
                // Über `pushedDraft` statt `NavigationLink(value:)`: So weiß die App, welcher Text offen ist,
                // und öffnet ihn nach dem Auf-/Zuklappen des Duo in der anderen Ansicht wieder.
                Button {
                    pushedDraftID = draft.id
                } label: {
                    HStack(spacing: 8) {
                        TextRow(draft: draft, compact: compact)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.forward")
                            .font(.sans(.footnote, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .modifier(DraggableUnlessLive(draft: draft))
        .listRowBackground(rowBackground(for: draft, tagged: tagged))
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                delete(draft)
            } label: {
                Label("Löschen", systemImage: "trash")
            }
            if !draft.phase.isLiveOrScheduled {
                Button {
                    planningDraft = draft
                } label: {
                    Label("Einplanen", systemImage: "calendar.badge.plus")
                }
                .tint(PlanEntry.Kind.planned.tint)
            }
        }
        .contextMenu {
            if !draft.phase.isLiveOrScheduled {
                Button("Einplanen…", systemImage: "calendar.badge.plus") { planningDraft = draft }
                if draft.plannedDate != nil {
                    Button("Termin entfernen", systemImage: "calendar.badge.minus") { draft.planAnnouncing(on: nil) }
                }
            }
            if draft.canBeAttached {
                Button("An anderen Text anhängen…", systemImage: "arrow.turn.down.right") { attachingDraft = draft }
            }
            Divider()
            Button("Löschen", systemImage: "trash", role: .destructive) { delete(draft) }
        }
        .tag(draft.id)
        .id(draft.id)
    }

    @ViewBuilder
    private var commentsHint: some View {
        if let count = inbox.pendingCount, count > 0 {
            Section {
                Button {
                    rootSelection.showsComments = true
                } label: {
                    HStack(spacing: 10) {
                        Label(count == 1 ? "1 Kommentar wartet" : "\(count) Kommentare warten",
                              systemImage: "bubble.left.and.text.bubble.right")
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward")
                            .font(.sans(.footnote, weight: .semibold))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(Paper.ground)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Öffnet die Kommentare")
                .listRowBackground(Paper.ink)
            }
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
                        .font(.sans(.footnote))
                        Spacer(minLength: 0)
                        Button {
                            app.dismissBackgroundIssue()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.sans(.footnote, weight: .semibold))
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
        } else {
            ContentUnavailableView {
                Label("Was geht dir durch den Kopf?", systemImage: "brain.head.profile")
                    .font(.sans(.title2, weight: .bold))
            } description: {
                Text("Fang einfach an – tippen oder sprechen. Ordnen und Feinschliff machen wir zusammen.")
                    .font(.sans(.callout))
            } actions: {
                Button { createText() } label: {
                    Text("Neuer Text").foregroundStyle(Paper.onAccent)
                }
                .buttonStyle(.hausschriftProminent)
                Button("Aus Vorlage …") { picksTemplate = true }
            }
        }
    }

    // MARK: Symbolleiste

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        #if os(iOS)
        ToolbarItem(placement: .topBarLeading) {
            Button {
                rootSelection.openSettings()
            } label: {
                Label("Einstellungen", systemImage: "gearshape")
            }
        }
        if selection == nil {
            // iPhone: Umschalter in der Mitte wie im Entwurf „Mischung · Texte“.
            ToolbarItem(placement: .principal) {
                Picker("Ansicht", selection: calendarBinding) {
                    Text("Liste").tag(false)
                    Text("Kalender").tag(true)
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        } else {
            calendarToggle
        }
        #else
        calendarToggle
        #endif
        ToolbarItem(placement: .primaryAction) {
            // Tippen = leeres Blatt, gedrückt halten bzw. Pfeil = aus Vorlage.
            Menu {
                Button("Leeres Blatt", systemImage: "square.and.pencil") { createText() }
                Button("Aus Vorlage …", systemImage: "doc.on.doc") { picksTemplate = true }
            } label: {
                Label("Neuer Text", systemImage: "plus")
            } primaryAction: {
                createText()
            }
            .buttonStyle(.glassProminent)
            .tint(Paper.accent)
            .help("Neuer Text (⌘N) – gedrückt halten für Vorlagen")
        }
    }

    private var calendarToggle: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { rootSelection.showsCalendar.toggle() }
            } label: {
                Label(rootSelection.showsCalendar ? "Liste zeigen" : "Kalender zeigen",
                      systemImage: rootSelection.showsCalendar ? "doc.text" : "calendar")
            }
            .help(rootSelection.showsCalendar ? "Zurück zur Liste" : "Redaktionsplan als Kalender")
        }
    }

    private var calendarBinding: Binding<Bool> {
        Binding(get: { rootSelection.showsCalendar },
                set: { value in withAnimation(reduceMotion ? nil : .snappy) { rootSelection.showsCalendar = value } })
    }

    // MARK: Öffnen & Anlegen

    /// Kalender auf dem iPhone: Auswahl eines Termins öffnet den Text im Stapel.
    private var pushSelection: Binding<UUID?> { $pushedDraftID }

    private func appeared() {
        // Aus der Split-Ansicht kommend (Duo zugeklappt): den dort offenen Text einmal wieder öffnen. Nur bei
        // diesem Wechsel – sonst spränge die Liste nach jedem Zurück erneut in den Text.
        if selection == nil, rootSelection.reopensTextInStack {
            rootSelection.reopensTextInStack = false
            if pushedDraftID == nil, let id = rootSelection.openDraftID, allDrafts.contains(where: { $0.id == id }) {
                pushedDraftID = id
                rootSelection.didOpenOnLaunch = true
                return
            }
        }
        guard selection == nil else {
            removeUntouchedTexts(keeping: selection?.wrappedValue, only: nil, olderThan: 10 * 60)
            return
        }
        if pushedDraftID == nil { removeUntouchedTexts(keeping: nil, only: nil, olderThan: 10 * 60) }
        guard opensLastTextOnLaunch, !rootSelection.didOpenOnLaunch else { return }
        rootSelection.didOpenOnLaunch = true
        if DemoData.opensDraft {
            pushedDraftID = allDrafts.first { DemoData.isOpenTarget($0) }?.id
            return
        }
        // Demo mit gewünschtem Startbereich (Liste, Kalender, Kommentare …): in der Liste bleiben.
        if DemoData.section != nil { return }
        if let last = Self.lastWorkedOn(in: allDrafts) {
            pushedDraftID = last.id
        } else if !allDrafts.isEmpty {
            createText()
        }
        // Ganz ohne Texte (Erststart, iCloud-Import steht noch aus): kein leeres Blatt anlegen, sondern die Liste
        // mit „Neuer Text“ zeigen – sonst entstünde auf jedem neuen Gerät ein Blatt, bevor der Bestand ankommt.
    }

    /// Zuletzt bearbeiteter, nicht veröffentlichter Text (leere Blätter zählen nicht).
    static func lastWorkedOn(in drafts: [Draft]) -> Draft? {
        drafts.first { $0.phase != .published && !$0.isUntouchedEmpty }
    }

    /// Öffnet einen (evtl. gerade erst eingefügten) Text – Split: auswählen, iPhone: in den Stapel.
    private func open(id: UUID, highlight: Bool = false) {
        rootSelection.showsCalendar = false
        Task { @MainActor in
            // Kurz warten, bis @Query den frisch gespeicherten Text liefert.
            for _ in 0..<20 where !allDrafts.contains(where: { $0.id == id }) {
                try? await Task.sleep(for: .milliseconds(25))
            }
            if highlight { highlightedID = id }
            if let selection {
                #if os(macOS)
                listGeneration += 1
                #endif
                selection.wrappedValue = id
                scrollTarget = id
            } else if allDrafts.contains(where: { $0.id == id }) {
                pushedDraftID = id
            }
        }
    }

    private func createText(template: BriefingTemplate? = nil) {
        let draft = Draft(phase: .editing)
        if let template { draft.apply(template: template) }
        context.insert(draft)
        // Nur Blätter, die dieses Gerät angelegt hat, darf es später als „leer liegengelassen“ aufräumen.
        if template == nil { LocalBlankSheets.register(draft.id) }
        if selection != nil {
            // Auswahl erst einen Lauf nach dem Einfügen: In derselben Transaktion zeichnete die Mac-Liste die neue
            // Zeile nur gut 20 pt hoch und oben abgeschnitten.
            open(id: draft.id)
        } else {
            rootSelection.showsCalendar = false
            pushedDraftID = draft.id
        }
    }

    // MARK: Löschen & Anhängen

    /// Löscht liegengelassene leere Blätter (nicht das gerade offene). Nur Blätter, die *dieses* Gerät angelegt
    /// hat, die nie Inhalt hatten und keinen Verlauf haben (`isDisposableBlankSheet`). `only`: nur dieses eine
    /// prüfen. `olderThan`: nur Blätter, die seit mindestens so vielen Sekunden unverändert sind.
    private func removeUntouchedTexts(keeping openID: UUID?, only candidateID: UUID?, olderThan age: TimeInterval = 0) {
        let cutoff = Date.now.addingTimeInterval(-age)
        var candidates: [Draft] = []
        for draft in allDrafts where LocalBlankSheets.contains(draft.id) {
            // Hat Inhalt bekommen: nie mehr Kandidat, auch wenn er später wieder geleert wird.
            guard draft.hasNeverHadContent else {
                LocalBlankSheets.forget(draft.id)
                continue
            }
            if draft.id != openID, draft.updatedAt <= cutoff, candidateID == nil || draft.id == candidateID,
               draft.isDisposableBlankSheet, app.activePipeline?.draft.id != draft.id {
                candidates.append(draft)
            }
        }
        guard !candidates.isEmpty else { return }
        Task {
            for draft in candidates {
                await TextRemoval.delete(draft, app: app, context: context, requiresUntouched: true)
            }
        }
    }

    private func delete(_ draft: Draft) {
        if selection?.wrappedValue == draft.id { selection?.wrappedValue = nil }
        Task { await TextRemoval.delete(draft, app: app, context: context) }
    }

    /// Text, Gedanken, Notizen, Links und Fotos wandern in den anderen Text; der angehängte verschwindet danach.
    /// Zwei getrennte Speichervorgänge: erst das Übernehmen (Anhänge sind dann Kopien am Ziel), dann das Löschen –
    /// so kann ein anderes Gerät beim iCloud-Abgleich nie per Cascade Anhänge mitlöschen.
    private func attach(_ source: Draft, to target: Draft) {
        if selection?.wrappedValue == source.id { selection?.wrappedValue = nil }
        Task {
            // Erst eine laufende Pipeline beenden, dann übernehmen – sonst schriebe sie hinterher hinein.
            await app.discardPipeline(for: source.id)
            guard source.modelContext != nil, !source.isDeleted,
                  target.modelContext != nil, !target.isDeleted else { return }
            target.absorb(source)
            do {
                try context.save()
            } catch {
                // Übernahme nicht gespeichert → den angehängten Text auf keinen Fall löschen.
                Announcer.announce("Anhängen hat nicht geklappt – der Text bleibt erhalten.")
                return
            }
            await TextRemoval.delete(source, app: app, context: context)
            try? context.save()
            Announcer.announce("Angehängt an „\(target.listTitle)“")
        }
    }
}

/// Löschen eines Textes samt seiner lokalen Begleiter (Verlauf, Teaser) – nach dem Stoppen seiner Pipeline.
@MainActor
enum TextRemoval {
    /// `requiresUntouched`: Aufräumen leerer Blätter – nach dem Warten noch einmal prüfen, dass das Blatt leer
    /// und von hier ist (in der Zwischenzeit kann getippt worden oder per iCloud Inhalt angekommen sein).
    static func delete(_ draft: Draft, app: AppModel, context: ModelContext, requiresUntouched: Bool = false) async {
        // Erst laufende Schritte abbrechen und abwarten – sonst schreibt eine Task in ein gelöschtes Objekt.
        await app.discardPipeline(for: draft.id)
        guard draft.modelContext != nil, !draft.isDeleted else { return }
        if requiresUntouched, !draft.isDisposableBlankSheet { return }
        let draftID = draft.id
        context.delete(draft)
        LocalBlankSheets.forget(draftID)
        // Erst speichern, dann die lokalen Begleiter entfernen: Scheitert das Speichern, bleibt wenigstens der
        // Verlauf – der Text kommt mit dem nächsten Speichern weg oder bleibt (dann samt Verlauf) erhalten.
        do {
            try context.save()
        } catch {
            return
        }
        DraftHistoryStore.shared.remove(draftID: draftID)
        SocialTeaserStore.remove(for: draftID)
    }
}

/// Ziehen auf Kalendertage – nur für Texte, die noch nicht in WordPress geplant oder online sind.
private struct DraggableUnlessLive: ViewModifier {
    let draft: Draft

    func body(content: Content) -> some View {
        if draft.phase.isLiveOrScheduled {
            content
        } else {
            content.draggable(draft.id.uuidString)
        }
    }
}

/// Suche über der Liste (Mac: in der Seitenleiste).
private struct TextSearchModifier: ViewModifier {
    @Binding var text: String

    func body(content: Content) -> some View {
        #if os(macOS)
        content.searchable(text: $text, placement: .sidebar, prompt: "Texte durchsuchen")
        #else
        content.searchable(text: $text, prompt: "Texte durchsuchen")
        #endif
    }
}

extension Draft {
    /// Titel für Listen und Fenster: Titel, sonst Thema, sonst der Anfang der Gedanken bzw. des Textes.
    var listTitle: String {
        if title.nonEmpty != nil || topic.nonEmpty != nil { return displayTitle }
        if let start = Draft.topic(from: thoughts).nonEmpty { return start }
        let text = Draft.plainPreview(of: MarkdownTools.strippingLeadingTitle(markdown), limit: 400)
        if let start = Draft.topic(from: text).nonEmpty { return start }
        return "Neuer Text"
    }

    /// Frisch per „Neuer Text“ angelegt und nie angefasst – darf weg.
    var isUntouchedEmpty: Bool {
        (phase == .briefing || phase == .editing)
            && topic.trimmed.isEmpty && notes.trimmed.isEmpty && personalMoment.trimmed.isEmpty
            && thoughts.trimmed.isEmpty
            && linksText.trimmed.isEmpty && markdown.trimmed.isEmpty && title.trimmed.isEmpty
            && outlineData == nil && wpPostID == nil && plannedDate == nil
            && (attachments ?? []).isEmpty
    }

    /// Darf in einen anderen Text wandern (und danach verschwinden)? Nie, was schon in WordPress liegt.
    var canBeAttached: Bool {
        wpPostID == nil && !phase.isLiveOrScheduled && phase != .writing
    }

    /// Suche: Titel, Thema, Gedanken, Text, Schlagwörter – ohne Groß/Klein und Akzente, ohne Kopien
    /// der (womöglich langen) Texte.
    func matches(_ query: String) -> Bool {
        listTitle.localizedStandardContains(query)
            || topic.localizedStandardContains(query)
            || thoughts.localizedStandardContains(query)
            || tagsText.localizedStandardContains(query)
            || markdown.localizedStandardContains(query)
    }
}

/// Eine Zeile: ggf. Foto, Titel, Ausschnitt und das passende Datum (geändert, vorgemerkt, erscheint, erschienen).
struct TextRow: View {
    let draft: Draft
    /// Notizen: kompakter, ohne Vorschau.
    var compact = false
    /// In der Seitenleiste ausgewählt.
    var isSelected = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Die Zeile liegt auf der eigenen Akzent-Auswahlfläche der Liste.
    private var onAccent: Bool { isSelected }

    /// Schrift auf der Auswahlfläche: Die Liste zeichnet die Auswahl selbst in `Paper.accent` (`rowBackground`).
    private var selectedPrimary: AnyShapeStyle { AnyShapeStyle(Paper.onAccent) }
    private var secondaryStyle: AnyShapeStyle {
        onAccent ? AnyShapeStyle(Paper.onAccent.opacity(0.8)) : AnyShapeStyle(.secondary)
    }

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        // Bei Bedienungshilfen-Größen untereinander statt nebeneinander – sonst bleibt für den Titel kaum Platz.
        let rowLayout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        let preview = draft.listPreview
        rowLayout {
            VStack(alignment: .leading, spacing: 3) {
                Text(draft.listTitle)
                    .font(compact ? .sans(.body) : .sans(.headline, weight: .medium))
                    .foregroundStyle(onAccent ? selectedPrimary : AnyShapeStyle(Paper.ink))
                    .lineLimit(isLarge ? 6 : 2)
                if !compact, !preview.isEmpty {
                    Text(preview)
                        .font(.sans(.subheadline))
                        .foregroundStyle(secondaryStyle)
                        .lineLimit(isLarge ? 6 : 2)
                }
                metaLine
                    .font(.sans(.caption))
                    .foregroundStyle(secondaryStyle)
                    .padding(.top, 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let chip = scheduleChip {
                Text(chip)
                    .font(.sans(.caption, weight: .medium))
                    .foregroundStyle(Paper.accentDeep)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Paper.inserted, in: .rect(cornerRadius: 8))
                    .accessibilityHidden(true)
            }
            // Nur ein echtes Foto als Vorschau – ein Platzhaltersymbol trug keine Information.
            if let image = draft.firstImage {
                AttachmentThumb(attachment: image, size: 48)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, compact ? 2 : 4)
        // Mindesthöhe: Eine frisch eingefügte Zeile darf nie als schmaler Streifen erscheinen.
        .frame(minHeight: 44)
        // Eine Zeile = ein VoiceOver-Element: „Titel, Ausschnitt, vor 2 Stunden“.
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var metaLine: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                             : AnyLayout(HStackLayout(spacing: 8))
        layout {
            dateText.lineLimit(isLarge ? nil : 1)
            if let planned = draft.plannedDate, !draft.phase.isLiveOrScheduled {
                Label {
                    Text(PlanCalendar.shortDay(planned))
                } icon: {
                    Image(systemName: "calendar")
                        .foregroundStyle(onAccent ? AnyShapeStyle(.secondary) : AnyShapeStyle(PlanEntry.Kind.planned.tint))
                }
                .accessibilityLabel("Vorgemerkt für \(PlanCalendar.dayTitle(planned))")
            }
            if draft.phase == .inWordPress {
                Label("In WordPress", systemImage: "tray.and.arrow.up")
            }
        }
    }

    /// Datums-Chip für in WordPress Geplantes: „Fr., 09:00“.
    private var scheduleChip: String? {
        if draft.phase == .scheduled, let date = draft.scheduledAt {
            return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        }
        return nil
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
