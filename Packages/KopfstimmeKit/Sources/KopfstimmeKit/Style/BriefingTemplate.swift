import Foundation

/// Vorlage für wiederkehrende Beitragsformate (Rezension, Reisebericht, Rückblick …).
///
/// Eine Vorlage füllt nur leere Felder eines Briefings: Stichpunkt-Gerüst, Stimmung, Länge, Kategorie-Vorschlag.
/// Die Gliederungs-Hinweise landen als eigener Abschnitt in den Notizen – so erreichen sie Gliederung und Entwurf
/// über den bestehenden Briefing-Kanal, ohne neues Feld. Das Thema bleibt leer; `topicPlaceholder` ist nur ein
/// Vorschlag für das Eingabefeld.
public struct BriefingTemplate: Sendable, Codable, Identifiable, Equatable, Hashable {
    public var id: String
    public var name: String
    /// SF-Symbol.
    public var symbol: String
    public var topicPlaceholder: String
    /// Stichpunkt-Gerüst für die Notizen (Markdown-Liste).
    public var notesScaffold: String
    public var mood: Mood
    public var length: TargetLength
    /// Aufbau-Hinweise („Erst das Fazit, dann …“) – werden an die Notizen angehängt.
    public var outlineHints: [String]
    public var category: String?
    /// Mitgelieferte Vorlage (nicht löschbar, nicht editierbar).
    public var isBuiltIn: Bool

    /// Überschrift des Hinweis-Abschnitts in den Notizen.
    public static let hintsHeading = "Aufbau-Idee (Vorlage):"
    public static let defaultSymbol = "doc.badge.plus"

    public init(id: String, name: String, symbol: String, topicPlaceholder: String, notesScaffold: String,
                mood: Mood, length: TargetLength, outlineHints: [String] = [], category: String? = nil,
                isBuiltIn: Bool = false) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.topicPlaceholder = topicPlaceholder
        self.notesScaffold = notesScaffold
        self.mood = mood
        self.length = length
        self.outlineHints = outlineHints
        self.category = category
        self.isBuiltIn = isBuiltIn
    }

    enum CodingKeys: String, CodingKey {
        case id, name, symbol, topicPlaceholder, notesScaffold, mood, length, outlineHints, category, isBuiltIn
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        symbol = try c.decodeIfPresent(String.self, forKey: .symbol) ?? Self.defaultSymbol
        topicPlaceholder = try c.decodeIfPresent(String.self, forKey: .topicPlaceholder) ?? ""
        notesScaffold = try c.decodeIfPresent(String.self, forKey: .notesScaffold) ?? ""
        mood = (try? c.decodeIfPresent(Mood.self, forKey: .mood)) ?? .begeistert
        length = (try? c.decodeIfPresent(TargetLength.self, forKey: .length)) ?? .mittel
        outlineHints = try c.decodeIfPresent([String].self, forKey: .outlineHints) ?? []
        category = try c.decodeIfPresent(String.self, forKey: .category)
        isBuiltIn = try c.decodeIfPresent(Bool.self, forKey: .isBuiltIn) ?? false
    }

    // MARK: - Anwenden

    /// Füllt nur leere Felder. Stimmung und Länge übernimmt die Vorlage nur bei einem inhaltlich leeren Briefing
    /// (Thema, Notizen, persönlicher Moment leer) – sonst bleiben sie deine Wahl. Mehrfaches Anwenden ändert nichts.
    public func apply(to briefing: Briefing) -> Briefing {
        var result = briefing
        let isBlank = Self.isBlank(briefing.topic) && Self.isBlank(briefing.notes)
            && Self.isBlank(briefing.personalMoment)
        if isBlank {
            result.mood = mood
            result.length = length
        }
        if Self.isBlank(result.notes) {
            result.notes = notesScaffold.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let hints = hintsSection, !result.notes.contains(Self.hintsHeading) {
            let base = result.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            result.notes = base.isEmpty ? hints : base + "\n\n" + hints
        }
        if Self.isBlank(result.category ?? ""), let category = category?.trimmingCharacters(in: .whitespaces),
           !category.isEmpty {
            result.category = category
        }
        return result
    }

    /// Notiz-Abschnitt mit den Aufbau-Hinweisen (`nil` ohne Hinweise).
    var hintsSection: String? {
        let hints = outlineHints.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !hints.isEmpty else { return nil }
        return Self.hintsHeading + "\n" + hints.map { "- \($0)" }.joined(separator: "\n")
    }

    // MARK: - Eigene Vorlagen

    /// Eigene Vorlage aus einem bestehenden Briefing („Als Vorlage speichern“). Ein eingefügter Hinweis-Abschnitt
    /// wird aus dem Gerüst entfernt; die Hinweise kommen separat.
    public static func custom(name: String, symbol: String, from briefing: Briefing,
                              outlineHints: [String] = []) -> BriefingTemplate {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSymbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        return BriefingTemplate(
            id: "custom." + UUID().uuidString.lowercased(),
            name: trimmedName.isEmpty ? "Eigene Vorlage" : trimmedName,
            symbol: trimmedSymbol.isEmpty ? defaultSymbol : trimmedSymbol,
            topicPlaceholder: briefing.topic.trimmingCharacters(in: .whitespacesAndNewlines),
            notesScaffold: removingHints(from: briefing.notes),
            mood: briefing.mood,
            length: briefing.length,
            outlineHints: outlineHints.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
            category: briefing.category,
            isBuiltIn: false
        )
    }

    /// Notizen ohne den Abschnitt „Aufbau-Idee (Vorlage)“.
    public static func removingHints(from notes: String) -> String {
        guard let range = notes.range(of: hintsHeading) else {
            return notes.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var lines = notes[range.upperBound...].components(separatedBy: "\n")
        // Hinweiszeilen („- …“) direkt nach der Überschrift überspringen, Rest behalten.
        if lines.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeFirst() }
        while let first = lines.first, first.trimmingCharacters(in: .whitespaces).hasPrefix("- ") { lines.removeFirst() }
        let before = notes[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        let after = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return [before, after].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// Die Aufbau-Hinweise, die eine Vorlage in die Notizen geschrieben hat (leer, wenn keine da sind).
    public static func outlineHints(in notes: String) -> [String] {
        guard let range = notes.range(of: hintsHeading) else { return [] }
        var hints: [String] = []
        for line in notes[range.upperBound...].components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty, hints.isEmpty { continue }
            guard t.hasPrefix("- ") else { break }
            hints.append(String(t.dropFirst(2)).trimmingCharacters(in: .whitespaces))
        }
        return hints
    }

    static func isBlank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    // MARK: - Mitgeliefert

    public static let builtIns: [BriefingTemplate] = [
        BriefingTemplate(
            id: "builtin.review", name: "Rezension", symbol: "star.leadinghalf.filled",
            topicPlaceholder: "Welches Buch, welcher Film, welches Produkt?",
            notesScaffold: """
            - Was ist es genau? (Titel, Hersteller/Autor, Preis)
            - Wie lange und wie genutzt bzw. gelesen/gesehen?
            - Was hat überzeugt?
            - Was hat gestört?
            - Für wen lohnt es sich – und für wen nicht?
            """,
            mood: .sachlich, length: .mittel,
            outlineHints: ["Mit einem persönlichen Einstieg statt einer Inhaltsangabe beginnen",
                           "Stärken und Schwächen ehrlich gegenüberstellen",
                           "Mit einem klaren Fazit enden"],
            isBuiltIn: true),
        BriefingTemplate(
            id: "builtin.travel", name: "Reisebericht", symbol: "airplane.departure",
            topicPlaceholder: "Wohin ging die Reise?",
            notesScaffold: """
            - Wann, wie lange, mit wem?
            - Anreise und erster Eindruck
            - Die schönsten Orte und Momente
            - Essen, Unterkunft, kleine Pannen
            - Tipps für alle, die hinwollen
            """,
            mood: .begeistert, length: .lang,
            outlineHints: ["Mit einer Szene vor Ort einsteigen",
                           "Chronologisch oder nach Orten gliedern",
                           "Konkrete Tipps am Ende bündeln"],
            category: "Reisen", isBuiltIn: true),
        BriefingTemplate(
            id: "builtin.recap", name: "Rückblick (Monat oder Jahr)", symbol: "calendar.badge.clock",
            topicPlaceholder: "Welcher Zeitraum?",
            notesScaffold: """
            - Was ist passiert? (die drei, vier großen Dinge)
            - Was war schön, was war schwer?
            - Was hab ich gelernt?
            - Was steht als Nächstes an?
            """,
            mood: .nachdenklich, length: .mittel,
            outlineHints: ["Kurzer Rückblick auf die Ausgangslage",
                           "Je Abschnitt ein Erlebnis oder Thema",
                           "Mit einem Ausblick enden"],
            isBuiltIn: true),
        BriefingTemplate(
            id: "builtin.howto", name: "Anleitung / How-to", symbol: "list.number",
            topicPlaceholder: "Was soll man danach können?",
            notesScaffold: """
            - Für wen ist das? Was braucht man vorher?
            - Die Schritte in der richtigen Reihenfolge
            - Typische Stolperfallen
            - Ergebnis: Woran merkt man, dass es geklappt hat?
            """,
            mood: .sachlich, length: .mittel,
            outlineHints: ["Kurz erklären, warum sich das lohnt",
                           "Schritte als nummerierte Liste",
                           "Stolperfallen und Tipps hervorheben"],
            isBuiltIn: true),
        BriefingTemplate(
            id: "builtin.thoughts", name: "Persönliche Gedanken", symbol: "brain.head.profile",
            topicPlaceholder: "Was geht dir gerade nicht aus dem Kopf?",
            notesScaffold: """
            - Der Auslöser: Was ist passiert?
            - Was denke bzw. fühle ich dazu?
            - Wo bin ich unsicher?
            - Wo lande ich am Ende?
            """,
            mood: .nachdenklich, length: .kurz,
            outlineHints: ["Mit dem konkreten Auslöser beginnen",
                           "Gedanken offen abwägen statt belehren",
                           "Mit einer Haltung oder offenen Frage enden"],
            isBuiltIn: true),
        BriefingTemplate(
            id: "builtin.list", name: "Liste („X Dinge, die …“)", symbol: "list.bullet.rectangle",
            topicPlaceholder: "X Dinge, die …",
            notesScaffold: """
            - Punkt 1:
            - Punkt 2:
            - Punkt 3:
            - Punkt 4:
            - Punkt 5:
            """,
            mood: .verspielt, length: .mittel,
            outlineHints: ["Kurze Einleitung, warum diese Liste",
                           "Je Punkt eine Zwischenüberschrift mit ein, zwei Absätzen",
                           "Den stärksten Punkt an den Anfang oder ans Ende"],
            isBuiltIn: true),
        BriefingTemplate(
            id: "builtin.event", name: "Veranstaltungsbericht", symbol: "person.3.sequence",
            topicPlaceholder: "Welche Veranstaltung?",
            notesScaffold: """
            - Was, wann, wo?
            - Warum war ich dort?
            - Highlights: Vorträge, Gespräche, Momente
            - Was nehme ich mit?
            - Würde ich wieder hingehen?
            """,
            mood: .begeistert, length: .mittel,
            outlineHints: ["Mit der Atmosphäre vor Ort einsteigen",
                           "Highlights statt vollständigem Protokoll",
                           "Persönliches Fazit zum Schluss"],
            isBuiltIn: true),
    ]
}
