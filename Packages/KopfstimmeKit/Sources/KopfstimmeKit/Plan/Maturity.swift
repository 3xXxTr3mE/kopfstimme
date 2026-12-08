import Foundation

/// Reifestufe eines Textes in der Liste „Texte“ – wird immer abgeleitet, nie gespeichert.
///
/// Reihenfolge der Regeln: Online > Geplant (in WordPress geplant oder im Plan vorgemerkt) >
/// Bereit (Titel und ≥ 300 Wörter, oder schon als WordPress-Entwurf angelegt) > In Arbeit (≥ 80 Wörter) > Notiz.
public enum Maturity: String, CaseIterable, Sendable, Comparable, Identifiable {
    case note, inProgress, ready, scheduled, online

    public var id: String { rawValue }

    /// Ab so vielen Wörtern ist ein Text „In Arbeit“.
    public static let inProgressWordCount = 80
    /// Ab so vielen Wörtern (plus Titel) ist ein Text „Bereit“.
    public static let readyWordCount = 300

    public var label: String {
        switch self {
        case .note: "Notiz"
        case .inProgress: "In Arbeit"
        case .ready: "Bereit"
        case .scheduled: "Geplant"
        case .online: "Online"
        }
    }

    /// SF-Symbol-Name.
    public var symbol: String {
        switch self {
        case .note: "note.text"
        case .inProgress: "pencil.line"
        case .ready: "checkmark.circle"
        case .scheduled: "calendar.badge.clock"
        case .online: "globe"
        }
    }

    private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    public static func < (lhs: Maturity, rhs: Maturity) -> Bool { lhs.rank < rhs.rank }

    public static func classify(isPublished: Bool, isScheduled: Bool, isPlanned: Bool, isInWordPress: Bool,
                                hasTitle: Bool, wordCount: Int) -> Maturity {
        if isPublished { return .online }
        if isScheduled || isPlanned { return .scheduled }
        if isInWordPress || (hasTitle && wordCount >= readyWordCount) { return .ready }
        if wordCount >= inProgressWordCount { return .inProgress }
        return .note
    }
}
