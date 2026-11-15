import SwiftUI
import SwiftData

/// Redaktionsplan: Monatsansicht mit Punkten pro Tag oder Agenda der nächsten 30 Tage.
/// Mit `selection` für die Split-Ansicht, ohne für den NavigationStack auf dem iPhone.
struct EditorialCalendarView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case month, agenda

        var id: String { rawValue }

        var title: String {
            switch self {
            case .month: "Monat"
            case .agenda: "Agenda"
            }
        }

        var symbol: String {
            switch self {
            case .month: "calendar"
            case .agenda: "list.bullet"
            }
        }
    }

    var selection: Binding<UUID?>?

    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.modelContext) private var context
    @Query(sort: \Draft.updatedAt, order: .reverse) private var drafts: [Draft]
    /// Bleibt je Fenster erhalten – auch über Drehen, Zuklappen und Neustart hinweg.
    @SceneStorage("plan.calendarMode") private var mode: Mode = .month
    @State private var month = PlanCalendar.startOfMonth(for: .now)
    @State private var selectedDay = PlanCalendar.calendar.startOfDay(for: .now)
    @State private var pushedDraft: Draft?
    @State private var planningDraft: Draft?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    /// Bei Bedienungshilfen-Schriftgrößen passt kein Monatsraster – dann immer die Agenda.
    private var usesAgendaOnly: Bool { dynamicTypeSize.isAccessibilitySize }
    private var effectiveMode: Mode { usesAgendaOnly ? .agenda : mode }

    var body: some View {
        let schedule = PlanSchedule(drafts: drafts, corpus: app.corpus)
        Group {
            switch effectiveMode {
            case .month:
                monthView(schedule)
            case .agenda:
                agendaView(schedule)
            }
        }
        .navigationTitle("Redaktionsplan")
        .toolbar {
            if !usesAgendaOnly {
                ToolbarItem(placement: .primaryAction) {
                    modeControl
                }
            }
        }
        // Überfällige „geplante“ Posts in WordPress nachfragen, alten Post-Cache auffrischen.
        .task { await app.refreshPlan(in: context) }
        .onAppear {
            if let demo = DemoData.calendarMode.flatMap(Mode.init(rawValue:)) { mode = demo }
        }
        .modifier(DraftPushDestination(isEnabled: selection == nil, item: $pushedDraft))
        .sheet(item: $planningDraft) { draft in
            PlanDateSheet(title: draft.displayTitle, initialDate: draft.plannedDate) { date in
                draft.planAnnouncing(on: date)
            }
            .measuresDisplayFold()
        }
    }

    /// iPhone: ein Knopf, der umschaltet – ein segmentierter Picker bekäme in der Glas-Symbolleiste einen
    /// doppelten Rand und drängt auf dem schmalen Außendisplay des Duo den Bereichs-Picker zusammen.
    /// Mac/iPad behalten den Picker (dort ist Platz, und beide Optionen sind sichtbar).
    @ViewBuilder
    private var modeControl: some View {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            let next: Mode = mode == .month ? .agenda : .month
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { mode = next }
            } label: {
                Label(next == .agenda ? "Als Agenda zeigen" : "Als Monat zeigen", systemImage: next.symbol)
            }
            .help(next == .agenda ? "Als Agenda zeigen" : "Als Monat zeigen")
        } else {
            modePicker
        }
        #else
        modePicker
        #endif
    }

    private var modePicker: some View {
        Picker("Ansicht", selection: $mode) {
            ForEach(Mode.allCases) { item in
                Label(item.title, systemImage: item.symbol)
                    .labelStyle(.iconOnly)
                    .tag(item)
            }
        }
        .pickerStyle(.segmented)
        .help("Monat oder Agenda")
    }

    // MARK: Monat

    private func monthView(_ schedule: PlanSchedule) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                monthHeader
                weekHint(schedule)
                MonthGrid(month: month, schedule: schedule, selectedDay: selectedDay,
                          onSelect: { selectedDay = $0 },
                          onDrop: planDrop)
                legend
                dayAgenda(schedule)
                unplannedIdeas
            }
            .padding()
        }
        // ⌘← / ⌘→ / ⌘T nur, solange der Plan den Fokus hat – im Texteditor bleiben die Kürzel beim Text.
        .focusable()
        .focusEffectDisabled()
        .focusedValue(\.calendarActions, CalendarActions(
            previousMonth: { shiftMonth(by: -1) },
            nextMonth: { shiftMonth(by: 1) },
            today: { showMonth(PlanCalendar.startOfMonth(for: .now)) }
        ))
    }

    private var monthHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(month.formatted(.dateTime.month(.wide).year().locale(PlanCalendar.locale)))
                .font(.title2.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        shiftMonth(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel("Vorheriger Monat")
                    .help("Vorheriger Monat (⌘←)")
                    Button("Heute") {
                        showMonth(PlanCalendar.startOfMonth(for: .now))
                    }
                    .accessibilityHint("Springt zum aktuellen Monat")
                    .help("Heute (⌘T)")
                    Button {
                        shiftMonth(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .accessibilityLabel("Nächster Monat")
                    .help("Nächster Monat (⌘→)")
                }
                .buttonStyle(.glass)
            }
        }
    }

    @ViewBuilder
    private func weekHint(_ schedule: PlanSchedule) -> some View {
        let week = PlanCalendar.week(containing: .now)
        if !week.isEmpty, week.allSatisfy({ schedule.entries(on: $0).isEmpty }) {
            Label("Noch nichts geplant diese Woche", systemImage: "calendar.badge.exclamationmark")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private var legend: some View {
        FlowLayout(spacing: 14) {
            ForEach(PlanEntry.Kind.allCases, id: \.self) { kind in
                HStack(spacing: 6) {
                    PlanKindMarker(kind: kind, size: 8)
                    Text(kind.label)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Legende")
    }

    private func dayAgenda(_ schedule: PlanSchedule) -> some View {
        let entries = schedule.entries(on: selectedDay)
        return VStack(alignment: .leading, spacing: 8) {
            Text(PlanCalendar.dayTitle(selectedDay))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if entries.isEmpty {
                Text("Für diesen Tag ist nichts geplant.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(entries) { entry in
                    entryButton(entry)
                        .padding(10)
                        .background(Color.secondary.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var unplannedIdeas: some View {
        let ideas = drafts.filter { $0.isIdea && $0.plannedDate == nil }
        if !ideas.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Ideen ohne Termin")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Group {
                    if PlanCalendar.isPast(selectedDay) {
                        Text("Wähl im Kalender einen Tag ab heute, um eine Idee vorzumerken.")
                    } else {
                        Text("Zieh eine Idee auf einen Tag – oder tipp sie an, um sie für \(PlanCalendar.shortDay(selectedDay)) vorzumerken.")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                FlowLayout(spacing: 8) {
                    ForEach(ideas.prefix(20)) { idea in
                        IdeaChip(draft: idea, day: selectedDay, isEnabled: !PlanCalendar.isPast(selectedDay),
                                 onChooseDay: { planningDraft = idea }) {
                            idea.planAnnouncing(on: selectedDay)
                        }
                    }
                }
            }
        }
    }

    // MARK: Agenda

    private func agendaView(_ schedule: PlanSchedule) -> some View {
        let days = schedule.agenda(days: 30)
        return List {
            ForEach(days) { day in
                Section(PlanCalendar.dayTitle(day.day)) {
                    ForEach(day.entries) { entry in
                        entryButton(entry)
                    }
                }
            }
        }
        .overlay {
            if days.isEmpty {
                ContentUnavailableView {
                    Label("Die nächsten 30 Tage sind noch leer", systemImage: "calendar")
                } description: {
                    Text("Merk dir eine Idee für einen Tag vor oder plan einen Post in WordPress.")
                }
                .centeredClearOfFold()
            }
        }
    }

    // MARK: Einträge

    private func entryButton(_ entry: PlanEntry) -> some View {
        Button {
            open(entry)
        } label: {
            PlanEntryRow(entry: entry)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if entry.kind == .planned, let draft = linkedDraft(for: entry) {
                Button("Anderen Tag wählen", systemImage: "calendar") { planningDraft = draft }
                Button("Termin entfernen", systemImage: "calendar.badge.minus") { draft.planAnnouncing(on: nil) }
            }
            if let link = entry.link {
                Button("Im Browser öffnen", systemImage: "safari") { openURL(link) }
            }
        }
        // Dieselben Aktionen für VoiceOver & Co. – das Kontextmenü allein ist schwer zu finden.
        .accessibilityActions {
            if entry.kind == .planned, let draft = linkedDraft(for: entry) {
                Button("Anderen Tag wählen") { planningDraft = draft }
                Button("Termin entfernen") { draft.planAnnouncing(on: nil) }
            }
            if let link = entry.link {
                Button("Im Browser öffnen") { openURL(link) }
            }
        }
    }

    private func linkedDraft(for entry: PlanEntry) -> Draft? {
        guard let id = entry.draftID else { return nil }
        return drafts.first { $0.id == id }
    }

    private func open(_ entry: PlanEntry) {
        if let draft = linkedDraft(for: entry) {
            if let selection {
                selection.wrappedValue = draft.id
            } else {
                pushedDraft = draft
            }
        } else if let link = entry.link {
            openURL(link)
        }
    }

    // MARK: Aktionen

    private func shiftMonth(by value: Int) {
        guard let target = PlanCalendar.calendar.date(byAdding: .month, value: value, to: month) else { return }
        showMonth(target)
    }

    private func showMonth(_ target: Date) {
        let calendar = PlanCalendar.calendar
        let start = PlanCalendar.startOfMonth(for: target)
        withAnimation(reduceMotion ? nil : .snappy) {
            month = start
            if calendar.isDate(start, equalTo: .now, toGranularity: .month) {
                selectedDay = calendar.startOfDay(for: .now)
            } else {
                selectedDay = start
            }
        }
    }

    /// Per Drag & Drop abgelegte Ideen bzw. Entwürfe (UUID-Strings) für den Tag vormerken.
    /// Meldet nur Erfolg, wenn wirklich etwas vorgemerkt wurde (sonst springt das Ziehen zurück).
    private func planDrop(_ ids: [String], on day: Date) -> Bool {
        let uuids = Set(ids.compactMap { UUID(uuidString: $0.trimmed) })
        guard !uuids.isEmpty, !PlanCalendar.isPast(day) else { return false }
        var planned = false
        for draft in drafts where uuids.contains(draft.id) {
            if draft.plan(on: day) { planned = true }
        }
        if planned {
            selectedDay = PlanCalendar.calendar.startOfDay(for: day)
            Announcer.announce("Vorgemerkt für \(PlanCalendar.dayTitle(day)).")
        }
        return planned
    }
}

// MARK: - Monatsraster

/// Das Monatsraster (Mo–So). Zellen sind Inhalt – kein Glas.
private struct MonthGrid: View {
    let month: Date
    let schedule: PlanSchedule
    let selectedDay: Date
    let onSelect: (Date) -> Void
    let onDrop: ([String], Date) -> Bool

    private struct Cell: Identifiable {
        let id: Int
        let date: Date?
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    private var cells: [Cell] {
        let calendar = PlanCalendar.calendar
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let weekday = calendar.component(.weekday, from: month)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        var result = (0..<leading).map { Cell(id: -1 - $0, date: nil) }
        for day in range {
            if let date = calendar.date(byAdding: .day, value: day - 1, to: month) {
                result.append(Cell(id: day, date: date))
            }
        }
        return result
    }

    var body: some View {
        let calendar = PlanCalendar.calendar
        let today = calendar.startOfDay(for: .now)
        let currentWeek = Set(PlanCalendar.week(containing: .now))
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(PlanCalendar.weekdaySymbols.indices, id: \.self) { index in
                Text(PlanCalendar.weekdaySymbols[index])
                    .font(.caption.weight(.semibold))
                    // Wochenende per Farbe *und* Gewicht etwas zurückgenommen – aber nie unter `.secondary`.
                    .foregroundStyle(.secondary)
                    .fontWeight(index >= 5 ? .regular : .semibold)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(PlanCalendar.weekdayNames[index])
            }
            ForEach(cells) { cell in
                if let date = cell.date {
                    let entries = schedule.entries(on: date)
                    let isGap = entries.isEmpty && date >= today && currentWeek.contains(date)
                    Button {
                        onSelect(date)
                    } label: {
                        DayCell(date: date,
                                entries: entries,
                                isToday: calendar.isDate(date, inSameDayAs: today),
                                isSelected: calendar.isDate(date, inSameDayAs: selectedDay),
                                isGap: isGap)
                    }
                    .buttonStyle(.plain)
                    .dropDestination(for: String.self) { ids, _ in
                        _ = onDrop(ids, date)
                    }
                } else {
                    Color.clear
                        .frame(minHeight: 44)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

/// Ein Tag im Raster: Zahl (heute hervorgehoben) und farbige Punkte für die Einträge.
private struct DayCell: View {
    let date: Date
    let entries: [PlanEntry]
    let isToday: Bool
    let isSelected: Bool
    let isGap: Bool

    private var dayNumber: Int { PlanCalendar.calendar.component(.day, from: date) }

    var body: some View {
        VStack(spacing: 4) {
            Text(dayNumber, format: .number)
                .font(.callout.weight(isToday ? .bold : .regular))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // „OnAccent“: hell weiß, dunkel schwarz – Weiß auf dem hellen Dunkelmodus-Akzent hätte nur ~2,7:1.
                .foregroundStyle(isToday ? Color("OnAccent") : Color.primary)
                .frame(minWidth: 28, minHeight: 28)
                .background {
                    if isToday {
                        Circle().fill(Color.accentColor)
                    }
                }
            HStack(spacing: 3) {
                ForEach(entries.prefix(3)) { entry in
                    PlanKindMarker(kind: entry.kind)
                }
                if entries.count > 3 {
                    Text("+")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
            }
            .frame(minHeight: 8)
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .padding(.vertical, 4)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
        }
        .overlay {
            if isGap {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var accessibilityText: String {
        var parts = [PlanCalendar.dayTitle(date)]
        if isToday { parts.append("heute") }
        if entries.isEmpty {
            parts.append(isGap ? "noch nichts geplant" : "keine Posts")
        } else {
            for kind in PlanEntry.Kind.allCases {
                let count = entries.filter { $0.kind == kind }.count
                if count > 0 { parts.append("\(count) \(kind.shortLabel)") }
            }
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Zeilen & Chips

/// Ein Eintrag in der Tagesliste bzw. Agenda.
struct PlanEntryRow: View {
    let entry: PlanEntry

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: entry.isIdea ? Phase.idea.symbol : entry.kind.symbol)
                .foregroundStyle(entry.kind.tint)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(.body)
                    .lineLimit(2)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: entry.draftID == nil ? "arrow.up.right" : "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        switch entry.kind {
        case .scheduled:
            "\(entry.kind.label) · \(entry.date.formatted(date: .omitted, time: .shortened)) Uhr"
        case .published:
            entry.draftID == nil ? "\(entry.kind.label) · nur in WordPress" : entry.kind.label
        case .planned:
            entry.isIdea ? "\(entry.kind.label) · Idee" : "\(entry.kind.label) · Entwurf"
        }
    }
}

/// Ziehbarer Chip für eine Idee ohne Termin.
private struct IdeaChip: View {
    let draft: Draft
    /// Der Tag, für den ein Tipp die Idee vormerkt.
    let day: Date
    /// `false`, solange ein vergangener Tag gewählt ist – Tippen merkt dann nichts vor.
    var isEnabled = true
    let onChooseDay: () -> Void
    let onTap: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let dragID = draft.id.uuidString
        let isLarge = dynamicTypeSize.isAccessibilitySize
        Button(action: { if isEnabled { onTap() } else { onChooseDay() } }) {
            // HStack statt Label: In Listen bekäme das Symbol sonst die breite Symbolspalte der Liste.
            HStack(spacing: 6) {
                Image(systemName: Phase.idea.symbol)
                Text(draft.displayTitle)
                    .lineLimit(isLarge ? 4 : 1)
                    .frame(maxWidth: isLarge ? .infinity : 220, alignment: .leading)
            }
            .font(.subheadline)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Phase.idea.tint.opacity(0.15), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .draggable(dragID)
        .contextMenu {
            Button("Anderen Tag wählen", systemImage: "calendar") { onChooseDay() }
        }
        .accessibilityActions {
            Button("Anderen Tag wählen", action: onChooseDay)
        }
        .accessibilityLabel("Idee: \(draft.displayTitle)")
        .accessibilityHint(isEnabled ? "Merkt die Idee für \(PlanCalendar.dayTitle(day)) vor" : "Wählt einen Tag aus")
    }
}

/// `navigationDestination` nur im NavigationStack (iPhone) – in der Split-Ansicht wählt die Auswahl.
struct DraftPushDestination: ViewModifier {
    let isEnabled: Bool
    @Binding var item: Draft?

    func body(content: Content) -> some View {
        if isEnabled {
            content.navigationDestination(item: $item) { draft in
                DraftDetailView(draft: draft)
            }
        } else {
            content
        }
    }
}
