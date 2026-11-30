import Foundation

/// JSON-Schemas für Structured Outputs. Regeln für strikte Schemas:
/// jedes Objekt hat `additionalProperties: false` und `required` = alle Properties.
/// Wörterbücher werden als Arrays von {key, value}-Objekten modelliert (siehe Wire-Typen unten).
/// Längen-/Zahlengrenzen (maxLength, minimum …) sind in strikten Schemas nicht erlaubt –
/// sie stehen im Prompt und werden lokal nachgezogen.
enum StyleSchemas {

    static let string: JSONValue = ["type": "string"]
    static let integer: JSONValue = ["type": "integer"]

    static func array(_ items: JSONValue) -> JSONValue {
        .object(["type": "array", "items": items])
    }

    static func stringEnum(_ values: [String]) -> JSONValue {
        .object(["type": "string", "enum": .array(values.map { JSONValue.string($0) })])
    }

    static func object(_ properties: [String: JSONValue]) -> JSONValue {
        .object([
            "type": "object",
            "properties": .object(properties),
            "required": .array(properties.keys.sorted().map { JSONValue.string($0) }),
            "additionalProperties": false
        ])
    }

    // MARK: Konkrete Schemas

    static let outline: JSONValue = object([
        "title": string,
        "hook": string,
        "sections": array(object([
            "heading": string,
            "points": array(string)
        ])),
        "closing": string
    ])

    static let critique: JSONValue = object([
        "scores": array(object([
            "dimension": stringEnum(Critique.dimensions),
            "score": integer
        ])),
        "issues": array(string),
        "revisedMarkdown": string
    ])

    /// Mit Kategorienliste wird `category` auf diese Werte + "" (= keine passende) beschränkt.
    static func metadata(categories: [String]) -> JSONValue {
        let unique = uniqueCategories(categories)
        return object([
            "titleOptions": array(string),
            "excerpt": string,
            "tags": array(string),
            "category": unique.isEmpty ? string : stringEnum(unique + [""]),
            "slug": string,
            "seoTitle": string,
            "metaDescription": string,
            "altTexts": array(object([
                "attachmentId": string,
                "altText": string
            ]))
        ])
    }

    static let learnings: JSONValue = object([
        "learnings": array(string)
    ])

    /// „Kopf ausleeren“: Briefing-Vorschlag + Rückfragen. `mood` ist eine `Mood` oder "" (keine erkennbare Stimmung),
    /// `category` mit Kategorienliste auf diese Werte + "" beschränkt.
    static func extraction(categories: [String]) -> JSONValue {
        let unique = uniqueCategories(categories)
        return object([
            "topic": string,
            "notes": string,
            "personalMoment": string,
            "mood": stringEnum(Mood.allCases.map(\.rawValue) + [""]),
            "length": stringEnum(TargetLength.allCases.map(\.rawValue)),
            "links": array(string),
            "category": unique.isEmpty ? string : stringEnum(unique + [""]),
            "questions": array(object([
                "text": string,
                "field": stringEnum(FollowUpQuestion.Field.allCases.map(\.rawValue))
            ]))
        ])
    }

    /// Getrimmt, ohne Leere, ohne Duplikate, Reihenfolge erhalten.
    static func uniqueCategories(_ categories: [String]) -> [String] {
        var unique: [String] = []
        for c in categories.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        where !c.isEmpty && !unique.contains(c) {
            unique.append(c)
        }
        return unique
    }
}

// MARK: - Wire-Typen (exakt passend zu den Schemas, camelCase)

struct OutlineWire: Decodable, Sendable, Equatable {
    struct Section: Decodable, Sendable, Equatable {
        var heading: String
        var points: [String]
    }
    var title: String
    var hook: String
    var sections: [Section]
    var closing: String

    var outline: Outline {
        Outline(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            hook: hook.trimmingCharacters(in: .whitespacesAndNewlines),
            sections: sections.map {
                Outline.Section(
                    heading: $0.heading.trimmingCharacters(in: .whitespacesAndNewlines),
                    points: $0.points.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                )
            },
            closing: closing.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
}

struct CritiqueWire: Decodable, Sendable, Equatable {
    struct Score: Decodable, Sendable, Equatable {
        var dimension: String
        var score: Int
    }
    var scores: [Score]
    var issues: [String]
    var revisedMarkdown: String

    /// Werte auf 1…5 klemmen, max. 8 Punkte, Markdown säubern.
    func critique(fallbackMarkdown: String) -> Critique {
        var dict: [String: Int] = [:]
        for s in scores { dict[s.dimension.lowercased()] = min(max(s.score, 1), 5) }
        let cleanedIssues = issues
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let revised = TextTools.cleanModelMarkdown(revisedMarkdown, dropLeadingH1: true)
        return Critique(
            scores: dict,
            issues: Array(cleanedIssues.prefix(8)),
            revisedMarkdown: revised.isEmpty ? fallbackMarkdown : revised
        )
    }
}

struct MetadataWire: Decodable, Sendable, Equatable {
    struct AltText: Decodable, Sendable, Equatable {
        var attachmentId: String
        var altText: String
    }
    var titleOptions: [String]
    var excerpt: String
    var tags: [String]
    var category: String
    var slug: String
    var seoTitle: String
    var metaDescription: String
    var altTexts: [AltText]

    /// Lokale Nachbearbeitung: Slug neu normalisieren, Längen klemmen, Kategorie validieren,
    /// Alt-Texte nur für bekannte Anhänge (Fallback: Bildunterschrift).
    func metadata(attachments: [BriefingAttachment], categories: [String]) -> PostMetadata {
        func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

        var titles: [String] = []
        for t in titleOptions.map(trim) {
            let key = TextTools.comparisonKey(t)
            guard !key.isEmpty, !titles.contains(where: { TextTools.comparisonKey($0) == key }) else { continue }
            titles.append(t)
        }
        titles = Array(titles.prefix(5))

        var cleanTags: [String] = []
        for raw in tags {
            let t = trim(raw).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            guard !t.isEmpty, !cleanTags.contains(where: { $0.lowercased() == t.lowercased() }) else { continue }
            cleanTags.append(t)
        }
        cleanTags = Array(cleanTags.prefix(8))

        let wanted = trim(category).lowercased()
        let matchedCategory = wanted.isEmpty ? nil : categories.first { trim($0).lowercased() == wanted }

        var slugValue = TextTools.slugify(slug)
        if slugValue.isEmpty { slugValue = TextTools.slugify(titles.first ?? "") }

        var seo = trim(seoTitle)
        if seo.isEmpty { seo = titles.first ?? "" }

        var alts: [String: String] = [:]
        let byID = Dictionary(altTexts.map { (trim($0.attachmentId), trim($0.altText)) }, uniquingKeysWith: { a, _ in a })
        for attachment in attachments where attachment.isImage {
            if let alt = byID[attachment.id], !alt.isEmpty {
                alts[attachment.id] = TextTools.clamp(alt, maxLength: 250)
            } else if !trim(attachment.caption).isEmpty {
                alts[attachment.id] = trim(attachment.caption)
            }
        }

        return PostMetadata(
            titleOptions: titles,
            excerpt: trim(excerpt),
            tags: cleanTags,
            category: matchedCategory,
            slug: slugValue,
            seoTitle: TextTools.clamp(seo, maxLength: 60),
            metaDescription: TextTools.clamp(trim(metaDescription), maxLength: 155, ellipsis: true),
            altTexts: alts
        )
    }
}

struct LearningsWire: Decodable, Sendable, Equatable {
    var learnings: [String]

    /// Max. 5, ohne Leere, ohne Duplikate untereinander und zu bestehenden Lernnotizen.
    func filtered(existing: [String]) -> [String] {
        var seen = Set(existing.map(TextTools.comparisonKey))
        var result: [String] = []
        for raw in learnings {
            var rule = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if rule.hasPrefix("- ") { rule.removeFirst(2) }
            let key = TextTools.comparisonKey(rule)
            guard !key.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            result.append(rule)
            if result.count == 5 { break }
        }
        return result
    }
}

struct BriefingExtractionWire: Decodable, Sendable, Equatable {
    struct Question: Decodable, Sendable, Equatable {
        var text: String
        var field: String
    }
    var topic: String
    var notes: String
    var personalMoment: String
    var mood: String
    var length: String
    var links: [String]
    var category: String
    var questions: [Question]

    /// Lokale Nachbearbeitung – das Modell schlägt vor, der Code entscheidet:
    /// - `existing` hat Vorrang: nicht-leere Felder bleiben, bei `notes` werden nur neue Zeilen angehängt.
    /// - Links nur, wenn sie wörtlich in `thoughts` stehen; alle dort gefundenen http(s)-URLs kommen dazu.
    /// - Kategorie nur aus `categories` (sonst bleibt die vorhandene bzw. nil).
    /// - Stimmung "" → `moodDetected == false`, `existing.mood` bleibt.
    /// - Länge „mittel“ gilt als „kein Hinweis“ → `existing.length` bleibt.
    /// - Höchstens 3 Rückfragen, ohne Leere und Duplikate.
    func extraction(thoughts: String, existing: Briefing, categories: [String]) -> BriefingExtraction {
        func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

        var briefing = existing

        if trim(existing.topic).isEmpty { briefing.topic = trim(topic) }
        if trim(existing.personalMoment).isEmpty { briefing.personalMoment = trim(personalMoment) }
        briefing.notes = BriefingExtraction.mergeNotes(existing: existing.notes, extracted: notes)

        let detectedMood = Mood(rawValue: trim(mood).lowercased())
        if let detectedMood { briefing.mood = detectedMood }

        if let detectedLength = TargetLength(rawValue: trim(length).lowercased()), detectedLength != .mittel {
            briefing.length = detectedLength
        }

        briefing.links = BriefingExtraction.mergeLinks(existing: existing.links, proposed: links, thoughts: thoughts)

        if trim(existing.category ?? "").isEmpty {
            let wanted = trim(category).lowercased()
            briefing.category = wanted.isEmpty
                ? nil
                : SchemaCategories.match(wanted, in: categories)
        }

        var result: [FollowUpQuestion] = []
        for q in questions {
            let text = trim(q.text)
            guard !text.isEmpty,
                  !result.contains(where: { TextTools.comparisonKey($0.text) == TextTools.comparisonKey(text) })
            else { continue }
            let field = FollowUpQuestion.Field(rawValue: trim(q.field)) ?? .notes
            result.append(FollowUpQuestion(text: text, field: field))
            if result.count == BriefingExtraction.maxQuestions { break }
        }

        return BriefingExtraction(briefing: briefing, moodDetected: detectedMood != nil, questions: result)
    }
}

enum SchemaCategories {
    /// Kanonischer Name aus der Liste (Groß-/Kleinschreibung egal), sonst nil.
    static func match(_ wanted: String, in categories: [String]) -> String? {
        let key = wanted.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        return StyleSchemas.uniqueCategories(categories).first { $0.lowercased() == key }
    }
}
