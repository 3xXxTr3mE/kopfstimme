import Foundation

/// Lebenszyklus eines Entwurfs – von der losen Idee über das Briefing bis zum veröffentlichten Post.
enum Phase: String, CaseIterable, Codable, Sendable, Identifiable {
    case idea, briefing, outline, writing, editing, inWordPress, scheduled, published

    var id: String { rawValue }

    var label: String {
        switch self {
        case .idea: "Idee"
        case .briefing: "Gedanken"
        case .outline: "Gliederung"
        case .writing: "Schreibt…"
        case .editing: "Feinschliff"
        case .inWordPress: "In WordPress"
        case .scheduled: "Geplant"
        case .published: "Live"
        }
    }

    var symbol: String {
        switch self {
        case .idea: "lightbulb"
        case .briefing: "text.bubble"
        case .outline: "list.bullet.indent"
        case .writing: "pencil.line"
        case .editing: "text.cursor"
        case .inWordPress: "tray.and.arrow.up"
        case .scheduled: "calendar.badge.clock"
        case .published: "checkmark.seal"
        }
    }

    /// Phasen, in denen der Text bereits existiert (Editor statt Briefing/Gliederung).
    var hasText: Bool {
        switch self {
        case .idea, .briefing, .outline: false
        default: true
        }
    }

    /// Der Post ist in WordPress öffentlich oder geplant – Änderungen nur mit Bestätigung.
    var isLiveOrScheduled: Bool { self == .published || self == .scheduled }
}

/// Art eines Anhangs im Briefing.
enum AttachmentKind: String, Codable, Sendable {
    case image, pdf
}

extension String {
    /// `nil`, wenn der String nur aus Leerraum besteht – sonst der unveränderte String.
    var nonEmpty: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }

    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Kleine JSON-Helfer für die in SwiftData abgelegten Kit-Typen.
enum JSONCoding {
    static func encode<T: Encodable>(_ value: T?) -> Data? {
        guard let value else { return nil }
        return try? JSONEncoder().encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data?) -> T? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
