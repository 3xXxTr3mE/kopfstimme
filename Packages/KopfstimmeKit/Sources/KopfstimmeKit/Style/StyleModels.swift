import Foundation

// MARK: - Mood

/// Grundstimmung eines Beitrags – steuert Tonlage und Dramaturgie des Entwurfs.
public enum Mood: String, Sendable, Codable, CaseIterable, Identifiable {
    case begeistert, nachdenklich, genervt, nostalgisch, sachlich, verspielt

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .begeistert: "Begeistert"
        case .nachdenklich: "Nachdenklich"
        case .genervt: "Genervt"
        case .nostalgisch: "Nostalgisch"
        case .sachlich: "Sachlich"
        case .verspielt: "Verspielt"
        }
    }

    public var symbol: String {
        switch self {
        case .begeistert: "star.fill"
        case .nachdenklich: "brain.head.profile"
        case .genervt: "cloud.bolt.fill"
        case .nostalgisch: "clock.arrow.circlepath"
        case .sachlich: "doc.text.magnifyingglass"
        case .verspielt: "party.popper.fill"
        }
    }

    /// Regieanweisung für den Prompt.
    var promptHint: String {
        switch self {
        case .begeistert:
            "Echte, begründete Begeisterung: Man soll spüren, dass ich das Ding nicht mehr aus der Hand legen will. Freude an Details, Vorfreude, kleine Aha-Momente. Trotzdem ehrlich bleiben und Schwächen nicht verschweigen – Begeisterung ist kein Werbetext."
        case .nachdenklich:
            "Ruhig und reflektiert: laut nachdenken, sich selbst Fragen stellen, abwägen, Zweifel zugeben. Etwas längere Sätze sind erlaubt, Pointen leiser. Am Ende eine Haltung, keine Belehrung."
        case .genervt:
            "Ehrlich genervt, aber mit Humor: Frust wird konkret benannt (was genau nervt, seit wann, wie oft), mit Selbstironie gewürzt. Kein Rant ohne Substanz, keine Beleidigungen – am Ende ein konstruktiver Gedanke oder ein resigniertes Schmunzeln."
        case .nostalgisch:
            "Warm und erinnernd: Damals-Momente, Gerüche, Geräusche, das erste Gerät, das Gefühl von früher – aber nur Erinnerungen, die im Briefing stehen. Brücke ins Heute schlagen, ohne kitschig zu werden."
        case .sachlich:
            "Klar und informativ, aber weiterhin persönlich: Ich-Perspektive, eigene Einordnung, ein Augenzwinkern ist erlaubt. Fakten stehen im Vordergrund, Gefühle eher in einem Nebensatz. Kein Datenblatt, kein Pressetext."
        case .verspielt:
            "Leicht, frech, mit Spaß am Formulieren: Wortspiele, überraschende Vergleiche, kleine Übertreibungen mit Augenzwinkern. Nicht albern und nicht auf Kosten anderer – der Inhalt bleibt ernst gemeint."
        }
    }
}

// MARK: - TargetLength

public enum TargetLength: String, Sendable, Codable, CaseIterable, Identifiable {
    case kurz, mittel, lang

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .kurz: "Kurz"
        case .mittel: "Mittel"
        case .lang: "Lang"
        }
    }

    public var approxWords: Int {
        switch self {
        case .kurz: 500
        case .mittel: 900
        case .lang: 1500
        }
    }

    /// Empfohlene Anzahl Zwischenüberschriften (für Gliederung & Entwurf).
    var sectionRange: ClosedRange<Int> {
        switch self {
        case .kurz: 2...3
        case .mittel: 3...5
        case .lang: 4...7
        }
    }
}

// MARK: - Briefing

public struct Briefing: Sendable, Codable, Equatable {
    public var topic: String
    public var notes: String              // Stichpunkte / transkribiertes Sprachmemo
    public var personalMoment: String     // "Was hat das mit dir gemacht?"
    public var mood: Mood
    public var length: TargetLength
    public var links: [URL]
    public var category: String?

    public init(topic: String = "", notes: String = "", personalMoment: String = "", mood: Mood = .begeistert,
                length: TargetLength = .mittel, links: [URL] = [], category: String? = nil) {
        self.topic = topic
        self.notes = notes
        self.personalMoment = personalMoment
        self.mood = mood
        self.length = length
        self.links = links
        self.category = category
    }
}

// MARK: - BriefingAttachment

public struct BriefingAttachment: Sendable, Identifiable, Equatable {
    public enum Kind: Sendable, Equatable {
        case image(mediaType: String)
        case pdf
    }

    public var id: String                 // stabil, wird in Markdown als kopfstimme-image://<id> referenziert
    public var kind: Kind
    public var data: Data                 // Bilder bereits verkleinert (≤ 2000 px), EXIF entfernt (App-Aufgabe)
    public var caption: String

    public init(id: String = UUID().uuidString, kind: Kind, data: Data, caption: String = "") {
        self.id = id
        self.kind = kind
        self.data = data
        self.caption = caption
    }

    var isImage: Bool {
        if case .image = kind { return true }
        return false
    }
}

// MARK: - StyleDossier

public struct StyleDossier: Sendable, Codable, Equatable {
    public var markdown: String           // der eigentliche Leitfaden, vom Nutzer editierbar
    public var learnings: [String]        // aus Korrekturen gelernt
    public var examplePostIDs: [Int]      // feste Lieblings-Beispiele
    public var version: Int
    public var updatedAt: Date

    public init(markdown: String = "", learnings: [String] = [], examplePostIDs: [Int] = [],
                version: Int = 1, updatedAt: Date = .now) {
        self.markdown = markdown
        self.learnings = learnings
        self.examplePostIDs = examplePostIDs
        self.version = version
        self.updatedAt = updatedAt
    }

    /// Leitfaden + Lernnotizen für den System-Prompt.
    public var promptText: String {
        let body = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        var text = "# Stil-Dossier\n"
        text += body.isEmpty
            ? "(Noch kein Dossier vorhanden – orientiere dich an den Beispieltexten und den Regeln.)"
            : body
        let rules = learnings
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !rules.isEmpty {
            text += "\n\n## Gelernt aus eigenen Korrekturen\n"
            text += rules.map { "- \($0)" }.joined(separator: "\n")
        }
        return text
    }
}

// MARK: - Outline

public struct Outline: Sendable, Codable, Equatable {
    public struct Section: Sendable, Codable, Equatable, Identifiable {
        public var id: UUID
        public var heading: String
        public var points: [String]
        public init(id: UUID = UUID(), heading: String, points: [String]) {
            self.id = id
            self.heading = heading
            self.points = points
        }
    }

    public var title: String
    public var hook: String               // Einstieg in einem Satz
    public var sections: [Section]
    public var closing: String            // Gedanke fürs Fazit

    public init(title: String = "", hook: String = "", sections: [Section] = [], closing: String = "") {
        self.title = title
        self.hook = hook
        self.sections = sections
        self.closing = closing
    }
}

// MARK: - PostMetadata

public struct PostMetadata: Sendable, Codable, Equatable {
    public var titleOptions: [String]     // 3–5
    public var excerpt: String
    public var tags: [String]
    public var category: String?
    public var slug: String
    public var seoTitle: String
    public var metaDescription: String    // ≤ 155 Zeichen
    public var altTexts: [String: String] // attachmentID → Alt-Text

    public init(titleOptions: [String] = [], excerpt: String = "", tags: [String] = [], category: String? = nil,
                slug: String = "", seoTitle: String = "", metaDescription: String = "",
                altTexts: [String: String] = [:]) {
        self.titleOptions = titleOptions
        self.excerpt = excerpt
        self.tags = tags
        self.category = category
        self.slug = slug
        self.seoTitle = seoTitle
        self.metaDescription = metaDescription
        self.altTexts = altTexts
    }
}

// MARK: - Critique

public struct Critique: Sendable, Codable, Equatable {
    /// Bewertete Dimensionen (Schlüssel in `scores`).
    public static let dimensions: [String] = ["stimme", "emotion", "struktur", "fakten", "lesefluss"]

    public var scores: [String: Int]      // Dimension → 1…5 (stimme, emotion, struktur, fakten, lesefluss)
    public var issues: [String]
    public var revisedMarkdown: String

    public init(scores: [String: Int] = [:], issues: [String] = [], revisedMarkdown: String = "") {
        self.scores = scores
        self.issues = issues
        self.revisedMarkdown = revisedMarkdown
    }
}

// MARK: - QuickRewrite

public enum QuickRewrite: String, Sendable, CaseIterable, Identifiable {
    case emotionaler, kuerzer, laenger, selbstironischer, sachlicher, klarer

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .emotionaler: "Emotionaler"
        case .kuerzer: "Kürzer"
        case .laenger: "Länger"
        case .selbstironischer: "Selbstironischer"
        case .sachlicher: "Sachlicher"
        case .klarer: "Klarer"
        }
    }

    public var instruction: String {
        switch self {
        case .emotionaler:
            "Mach die Passage emotionaler: Zeig deutlicher, was das Thema mit mir als Ich-Erzähler macht – Gefühl, Reaktion, kurzer innerer Monolog. Arbeite nur Gefühle heraus, die im Text oder Kontext schon angelegt sind; erfinde keine neuen Erlebnisse. Kein Kitsch, keine Superlativ-Kaskaden."
        case .kuerzer:
            "Kürze die Passage um etwa ein Drittel. Streiche Wiederholungen, Füllwörter und Nebensächliches. Pointen, persönliche Note und alle Fakten bleiben erhalten."
        case .laenger:
            "Bau die Passage um etwa die Hälfte aus: mehr Einordnung, ein anschauliches Beispiel oder die eigene Perspektive – nur aus dem vorhandenen Material. Keine neuen Fakten erfinden; wo etwas fehlt, setze [TODO: …]."
        case .selbstironischer:
            "Füge eine Prise Selbstironie hinzu: Die Ich-Stimme nimmt sich selbst mit einem Augenzwinkern auf die Schippe (Spieltrieb, Ungeduld, Kaufentscheidungen). Höchstens ein bis zwei Gags, nicht albern, nie auf Kosten anderer."
        case .sachlicher:
            "Formuliere sachlicher: weniger Ausrufezeichen und Überschwang, klarere Aussagen, Fakten vor Gefühl – aber weiter in der Ich-Perspektive und im gewohnten Tonfall. Kein Pressetext, kein Datenblatt."
        case .klarer:
            "Mach die Passage klarer und leichter lesbar: kürzere Sätze, eine Aussage pro Satz, logische Reihenfolge, Fachbegriffe in einem Halbsatz erklären. Ton und Inhalt bleiben gleich."
        }
    }

    public var symbol: String {
        switch self {
        case .emotionaler: "heart.fill"
        case .kuerzer: "scissors"
        case .laenger: "text.append"
        case .selbstironischer: "face.smiling"
        case .sachlicher: "list.bullet.clipboard"
        case .klarer: "sparkles"
        }
    }
}
