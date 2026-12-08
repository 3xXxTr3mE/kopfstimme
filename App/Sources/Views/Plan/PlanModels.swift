import SwiftUI
import SwiftData
import KopfstimmeKit

/// Kalender des Redaktionsplans: gregorianisch, deutsch, Woche beginnt am Montag.
enum PlanCalendar {
    static let locale = Locale(identifier: "de_DE")

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.timeZone = .current
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    /// Kurze Wochentage in der Reihenfolge Mo–So.
    static let weekdaySymbols = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
    static let weekdayNames = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]

    /// Gespeicherter Zeitpunkt für einen vorgemerkten Tag: 12 Uhr Ortszeit statt Mitternacht.
    /// So bleibt der Tag auch nach Zeitzonenwechsel (Reise, anderes Gerät per iCloud) derselbe –
    /// Mitternacht würde westlich davon auf den Vortag rutschen. DST-sicher, weil 12 Uhr immer existiert.
    static func anchor(for day: Date) -> Date {
        let calendar = calendar
        let start = calendar.startOfDay(for: day)
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: start) ?? start
    }

    /// Liegt der Tag vor heute?
    static func isPast(_ day: Date) -> Bool {
        let calendar = calendar
        return calendar.startOfDay(for: day) < calendar.startOfDay(for: .now)
    }

    static func startOfMonth(for date: Date) -> Date {
        let calendar = calendar
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? calendar.startOfDay(for: date)
    }

    /// Tage der aktuellen Woche (Mo–So), jeweils Tagesbeginn.
    static func week(containing date: Date) -> [Date] {
        let calendar = calendar
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: date) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }

    static func dayTitle(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))
    }

    static func shortDay(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale))
    }
}

/// Ein Eintrag im Redaktionsplan.
struct PlanEntry: Identifiable, Hashable {
    enum Kind: Int, CaseIterable, Hashable {
        /// In WordPress geplant (`scheduledAt`, Phase `.scheduled`).
        case scheduled
        /// Veröffentlicht.
        case published
        /// Nur lokal vorgemerkt (`plannedDate`).
        case planned

        var label: String {
            switch self {
            case .scheduled: "Geplant in WordPress"
            case .published: "Veröffentlicht"
            case .planned: "Vorgemerkt"
            }
        }

        var shortLabel: String {
            switch self {
            case .scheduled: "Geplant"
            case .published: "Live"
            case .planned: "Vorgemerkt"
            }
        }

        var tint: Color {
            switch self {
            case .scheduled: Phase.scheduled.tint
            case .published: Phase.published.tint
            case .planned: .orange
            }
        }

        var symbol: String {
            switch self {
            case .scheduled: "calendar.badge.clock"
            case .published: "checkmark.seal"
            case .planned: "bookmark"
            }
        }
    }

    let id: String
    let kind: Kind
    let date: Date
    let title: String
    /// Lokaler Text – `nil` bei Posts, die nur in WordPress existieren.
    let draftID: UUID?
    /// Noch kein Text, nur Notizen.
    let isIdea: Bool
    let link: URL?
}

/// Ein Tag der Agenda mit seinen Einträgen.
struct PlanDay: Identifiable {
    let day: Date
    let entries: [PlanEntry]
    var id: Date { day }
}

/// Baut aus Entwürfen und dem WordPress-Korpus die Einträge pro Tag.
@MainActor
struct PlanSchedule {
    let entries: [PlanEntry]
    private let byDay: [Date: [PlanEntry]]

    init(drafts: [Draft], corpus: [WPPost]) {
        let calendar = PlanCalendar.calendar
        let publishedDates = Dictionary(corpus.compactMap { post in
                                            post.status == .publish ? post.date.map { (post.id, $0) } : nil
                                        },
                                        uniquingKeysWith: { first, _ in first })
        var linkedPostIDs = Set<Int>()
        var result: [PlanEntry] = []

        for draft in drafts {
            if let postID = draft.wpPostID { linkedPostIDs.insert(postID) }
            let key = draft.id.uuidString
            switch draft.phase {
            case .scheduled:
                // WordPress hat den Post schon veröffentlicht (Korpus weiß es, lokal steht noch „geplant“).
                if let postID = draft.wpPostID, let date = publishedDates[postID] {
                    result.append(PlanEntry(id: key, kind: .published, date: date, title: draft.listTitle,
                                            draftID: draft.id, isIdea: false,
                                            link: draft.wpLink.flatMap { URL(string: $0) }))
                } else if let date = draft.scheduledAt ?? draft.plannedDate {
                    result.append(PlanEntry(id: key, kind: .scheduled, date: date, title: draft.listTitle,
                                            draftID: draft.id, isIdea: false, link: nil))
                }
            case .published:
                let date = draft.wpPostID.flatMap { publishedDates[$0] } ?? draft.scheduledAt ?? draft.updatedAt
                result.append(PlanEntry(id: key, kind: .published, date: date, title: draft.listTitle,
                                        draftID: draft.id, isIdea: false,
                                        link: draft.wpLink.flatMap { URL(string: $0) }))
            default:
                if let date = draft.plannedDate {
                    result.append(PlanEntry(id: key, kind: .planned, date: date, title: draft.listTitle,
                                            draftID: draft.id, isIdea: draft.markdown.nonEmpty == nil, link: nil))
                }
            }
        }

        for post in corpus where post.status == .publish && !linkedPostIDs.contains(post.id) {
            guard let date = post.date else { continue }
            let title = post.title.nonEmpty ?? "Ohne Titel"
            result.append(PlanEntry(id: "wp-\(post.id)", kind: .published, date: date, title: title,
                                    draftID: nil, isIdea: false, link: post.link))
        }

        result.sort { lhs, rhs in
            lhs.date == rhs.date ? lhs.kind.rawValue < rhs.kind.rawValue : lhs.date < rhs.date
        }
        entries = result
        byDay = Dictionary(grouping: result) { calendar.startOfDay(for: $0.date) }
    }

    func entries(on day: Date) -> [PlanEntry] {
        byDay[PlanCalendar.calendar.startOfDay(for: day)] ?? []
    }

    /// Einträge ab heute für die nächsten `days` Tage, nach Tag gruppiert.
    func agenda(from start: Date = .now, days: Int = 30) -> [PlanDay] {
        let calendar = PlanCalendar.calendar
        let first = calendar.startOfDay(for: start)
        guard let end = calendar.date(byAdding: .day, value: days, to: first) else { return [] }
        return byDay.keys
            .filter { $0 >= first && $0 < end }
            .sorted()
            .map { PlanDay(day: $0, entries: byDay[$0] ?? []) }
    }
}

extension Draft {
    /// Merkt die Idee bzw. den Entwurf für einen Tag vor. Posts, die in WordPress geplant oder live sind, bleiben unberührt.
    @discardableResult
    func plan(on day: Date?) -> Bool {
        guard !phase.isLiveOrScheduled else { return false }
        // Nie unbemerkt in die Vergangenheit – dort fände man die Idee nur noch im Raster des Vormonats.
        if let day, PlanCalendar.isPast(day) { return false }
        plannedDate = day.map(PlanCalendar.anchor(for:))
        updatedAt = .now
        return true
    }
}

extension Draft {
    /// Wie `plan(on:)`, sagt das Ergebnis aber per VoiceOver an.
    @MainActor
    func planAnnouncing(on day: Date?) {
        let name = displayTitle
        if let day, PlanCalendar.isPast(day) {
            Announcer.announce("Vergangene Tage kannst du nicht vormerken – wähl einen Tag ab heute.")
            return
        }
        guard plan(on: day) else {
            Announcer.announce("„\(name)“ ist schon in WordPress geplant oder live – der Termin bleibt.")
            return
        }
        if let day {
            Announcer.announce("„\(name)“ vorgemerkt für \(PlanCalendar.dayTitle(day)).")
        } else {
            Announcer.announce("Termin für „\(name)“ entfernt.")
        }
    }
}

extension PlanEntry.Kind {
    /// Form des Markers – unterscheidet die Arten auch ohne Farbe (Kreis, Quadrat, Raute).
    var markerSymbol: String {
        switch self {
        case .scheduled: "circle.fill"
        case .published: "square.fill"
        case .planned: "diamond.fill"
        }
    }
}

/// Punkt bzw. – bei „Ohne Farbe unterscheiden“ – Form für eine Eintragsart.
struct PlanKindMarker: View {
    let kind: PlanEntry.Kind
    var size: CGFloat = 6
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        Group {
            if differentiateWithoutColor {
                Image(systemName: kind.markerSymbol)
                    .resizable()
                    .scaledToFit()
            } else {
                Circle()
            }
        }
        .foregroundStyle(kind.tint)
        .frame(width: differentiateWithoutColor ? size + 2 : size, height: differentiateWithoutColor ? size + 2 : size)
        .accessibilityHidden(true)
    }
}
