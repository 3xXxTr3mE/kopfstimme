import Foundation
import Testing
@testable import KopfstimmeKit

/// Sammelt Verstöße gegen die Regeln für strikte Structured-Output-Schemas.
private func strictViolations(_ value: JSONValue, path: String = "$") -> [String] {
    guard case .object(let dict) = value else { return [] }
    var problems: [String] = []
    if dict["type"] == .string("object") {
        guard case .object(let props)? = dict["properties"] else { return ["\(path): properties fehlt"] }
        if dict["additionalProperties"] != .bool(false) { problems.append("\(path): additionalProperties != false") }
        let required: [String] = {
            guard case .array(let items)? = dict["required"] else { return [] }
            return items.compactMap { if case .string(let s) = $0 { return s } else { return nil } }
        }()
        if Set(required) != Set(props.keys) { problems.append("\(path): required != properties") }
        for (key, sub) in props { problems += strictViolations(sub, path: "\(path).\(key)") }
    }
    if dict["type"] == .string("array") {
        guard let items = dict["items"] else { return problems + ["\(path): items fehlt"] }
        problems += strictViolations(items, path: "\(path)[]")
    }
    for forbidden in ["maxLength", "minLength", "minimum", "maximum", "maxItems"] where dict[forbidden] != nil {
        problems.append("\(path): \(forbidden) nicht erlaubt")
    }
    return problems
}

private func properties(_ schema: JSONValue) -> [String: JSONValue] {
    guard case .object(let dict) = schema, case .object(let props)? = dict["properties"] else { return [:] }
    return props
}

@Suite("Stil – Schemas & Wire-Typen")
struct StyleSchemaTests {

    @Test func allSchemasAreStrict() {
        for schema in [StyleSchemas.outline, StyleSchemas.critique, StyleSchemas.learnings,
                       StyleSchemas.metadata(categories: []), StyleSchemas.metadata(categories: ["Apple"])] {
            #expect(strictViolations(schema).isEmpty, "\(strictViolations(schema))")
        }
    }

    @Test func schemaPropertyNamesMatchWireTypes() {
        #expect(Set(properties(StyleSchemas.outline).keys) == ["title", "hook", "sections", "closing"])
        #expect(Set(properties(StyleSchemas.critique).keys) == ["scores", "issues", "revisedMarkdown"])
        #expect(Set(properties(StyleSchemas.metadata(categories: [])).keys) ==
                ["titleOptions", "excerpt", "tags", "category", "slug", "seoTitle", "metaDescription", "altTexts"])
        #expect(Set(properties(StyleSchemas.learnings).keys) == ["learnings"])
    }

    @Test func metadataCategoryIsEnumWithEmptyOption() {
        let category = properties(StyleSchemas.metadata(categories: ["Apple", "Smart Home", "Apple"]))["category"]
        #expect(category == .object(["type": "string", "enum": ["Apple", "Smart Home", ""]]))
        let free = properties(StyleSchemas.metadata(categories: []))["category"]
        #expect(free == .object(["type": "string"]))
    }

    @Test func outlineWireDecodesAndConverts() throws {
        let json = """
        {"title":" Endlich Ruhe ","hook":"Ich schlief ein.","sections":[{"heading":"Stille","points":["ANC", " "]}],"closing":"Kaufen."}
        """
        let wire = try JSONDecoder().decode(OutlineWire.self, from: Data(json.utf8))
        let outline = wire.outline
        #expect(outline.title == "Endlich Ruhe")
        #expect(outline.sections.count == 1)
        #expect(outline.sections[0].points == ["ANC"])
    }

    @Test func critiqueWireClampsAndLimits() throws {
        let json = """
        {"scores":[{"dimension":"stimme","score":7},{"dimension":"fakten","score":0}],
         "issues":["1","2","3","4","5","6","7","8","9",""],
         "revisedMarkdown":"```markdown\\n# Titel\\n## Neu\\nText\\n```"}
        """
        let critique = try JSONDecoder().decode(CritiqueWire.self, from: Data(json.utf8))
            .critique(fallbackMarkdown: "alt")
        #expect(critique.scores == ["stimme": 5, "fakten": 1])
        #expect(critique.issues.count == 8)
        #expect(critique.revisedMarkdown == "## Neu\nText")

        let empty = CritiqueWire(scores: [], issues: [], revisedMarkdown: "  ").critique(fallbackMarkdown: "alt")
        #expect(empty.revisedMarkdown == "alt")
    }

    @Test func metadataWirePostProcessing() {
        let attachments = [
            BriefingAttachment(id: "a", kind: .image(mediaType: "image/png"), data: Data(), caption: "Unterschrift A"),
            BriefingAttachment(id: "b", kind: .image(mediaType: "image/png"), data: Data(), caption: "Unterschrift B"),
            BriefingAttachment(id: "p", kind: .pdf, data: Data(), caption: "PDF")
        ]
        let wire = MetadataWire(
            titleOptions: ["Titel eins", "titel EINS", " Titel zwei ", "", "3", "4", "5", "6"],
            excerpt: " Kurz. ",
            tags: ["#Apple", "apple", "HomeKit", " "],
            category: "smart home",
            slug: "Über Größe & Ärger – iPhone 17 Pro!",
            seoTitle: String(repeating: "Wort ", count: 20),
            metaDescription: String(repeating: "Beschreibung ", count: 20),
            altTexts: [.init(attachmentId: "a", altText: "Ein Mann hält AirPods"), .init(attachmentId: "x", altText: "?")]
        )
        let meta = wire.metadata(attachments: attachments, categories: ["Apple", "Smart Home"])
        #expect(meta.titleOptions == ["Titel eins", "Titel zwei", "3", "4", "5"])
        #expect(meta.excerpt == "Kurz.")
        #expect(meta.tags == ["Apple", "HomeKit"])
        #expect(meta.category == "Smart Home")
        #expect(meta.slug == "ueber-groesse-und-aerger-iphone-17-pro")
        #expect(meta.seoTitle.count <= 60)
        #expect(meta.metaDescription.count <= 155)
        #expect(meta.metaDescription.hasSuffix("…"))
        #expect(meta.altTexts == ["a": "Ein Mann hält AirPods", "b": "Unterschrift B"])
    }

    @Test func unknownCategoryBecomesNil() {
        let wire = MetadataWire(titleOptions: ["T"], excerpt: "", tags: [], category: "Kochen", slug: "",
                                seoTitle: "", metaDescription: "", altTexts: [])
        let meta = wire.metadata(attachments: [], categories: ["Apple"])
        #expect(meta.category == nil)
        #expect(meta.slug == "t")
        #expect(meta.seoTitle == "T")
    }

    @Test func learningsAreFilteredAndDeduplicated() {
        let wire = LearningsWire(learnings: ["- Keine Ausrufezeichen am Absatzende.", "keine ausrufezeichen am absatzende",
                                             "Kurze Sätze für Pointen.", "", "A1", "A2", "A3", "A4", "A5"])
        let result = wire.filtered(existing: ["Kurze Sätze für Pointen!"])
        #expect(result == ["Keine Ausrufezeichen am Absatzende.", "A1", "A2", "A3", "A4"])
    }
}
