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
        let cleaned = categories
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var unique: [String] = []
        for c in cleaned where !unique.contains(c) { unique.append(c) }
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
