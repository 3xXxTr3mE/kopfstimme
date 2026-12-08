import Foundation
import Testing
@testable import KopfstimmeKit

@Suite("Stil – Briefing-Vorlagen")
struct StyleTemplateTests {

    @Test func builtInsAreCompleteAndUnique() {
        let all = BriefingTemplate.builtIns
        #expect(all.count >= 7)
        #expect(Set(all.map(\.id)).count == all.count)
        for template in all {
            #expect(template.isBuiltIn)
            #expect(!template.name.isEmpty)
            #expect(!template.symbol.isEmpty)
            #expect(!template.topicPlaceholder.isEmpty)
            #expect(!template.notesScaffold.isEmpty)
            #expect(!template.outlineHints.isEmpty)
        }
        let names = all.map(\.name).joined(separator: " ")
        for expected in ["Rezension", "Reisebericht", "Rückblick", "Anleitung", "Gedanken", "Liste", "Veranstaltung"] {
            #expect(names.contains(expected), "fehlt: \(expected)")
        }
    }

    @Test func builtInsArePersonaNeutral() {
        let text = BriefingTemplate.builtIns
            .map { [$0.name, $0.topicPlaceholder, $0.notesScaffold, $0.outlineHints.joined()].joined() }
            .joined()
        for name in ["Patrick", "kopfnotiz", "Rathjen"] {
            #expect(!text.contains(name))
        }
    }

    @Test func applyFillsEmptyBriefing() throws {
        let template = try #require(BriefingTemplate.builtIns.first { $0.id == "builtin.review" })
        let result = template.apply(to: Briefing())
        #expect(result.mood == template.mood)
        #expect(result.length == template.length)
        #expect(result.notes.hasPrefix(template.notesScaffold))
        #expect(result.notes.contains(BriefingTemplate.hintsHeading))
        for hint in template.outlineHints { #expect(result.notes.contains("- \(hint)")) }
        #expect(result.category == template.category)
        // Das Thema bleibt leer – der Platzhalter ist nur ein Vorschlag für die Eingabe.
        #expect(result.topic.isEmpty)
    }

    @Test func applyKeepsExistingContent() {
        let template = BriefingTemplate(id: "t", name: "Test", symbol: "star", topicPlaceholder: "Worum?",
                                        notesScaffold: "- Gerüst", mood: .sachlich, length: .lang,
                                        outlineHints: ["Erst A", "dann B"], category: "Technik")
        let briefing = Briefing(topic: "Mein Thema", notes: "Eigene Notiz", personalMoment: "Moment",
                                mood: .verspielt, length: .kurz, category: "Apple")
        let result = template.apply(to: briefing)
        #expect(result.topic == "Mein Thema")
        #expect(result.personalMoment == "Moment")
        #expect(result.category == "Apple")
        // Mit Inhalt bleiben Stimmung und Länge deine Wahl.
        #expect(result.mood == .verspielt)
        #expect(result.length == .kurz)
        // Eigene Notizen bleiben stehen, die Aufbau-Hinweise kommen dazu (ohne Gerüst).
        #expect(result.notes.hasPrefix("Eigene Notiz"))
        #expect(!result.notes.contains("- Gerüst"))
        #expect(result.notes.contains("- Erst A"))
    }

    @Test func applyIsIdempotent() {
        let template = BriefingTemplate.builtIns[0]
        let once = template.apply(to: Briefing())
        let twice = template.apply(to: once)
        #expect(once == twice)
    }

    @Test func applyWithoutHintsAddsNoHeading() {
        let template = BriefingTemplate(id: "t", name: "Ohne", symbol: "star", topicPlaceholder: "x",
                                        notesScaffold: "", mood: .sachlich, length: .mittel, outlineHints: [])
        let result = template.apply(to: Briefing())
        #expect(result.notes.isEmpty)
        #expect(result.category == nil)
    }

    @Test func templateFromBriefingStripsHintsAndIsCustom() {
        let source = BriefingTemplate.builtIns[0].apply(to: Briefing(topic: "Ein Buch"))
        let custom = BriefingTemplate.custom(name: "  Meine Rezension ", symbol: "", from: source,
                                             outlineHints: ["Fazit zuerst"])
        #expect(!custom.isBuiltIn)
        #expect(custom.name == "Meine Rezension")
        #expect(custom.symbol == BriefingTemplate.defaultSymbol)
        #expect(custom.topicPlaceholder == "Ein Buch")
        #expect(!custom.notesScaffold.contains(BriefingTemplate.hintsHeading))
        #expect(custom.outlineHints == ["Fazit zuerst"])
        #expect(custom.mood == source.mood)
        #expect(custom.id.hasPrefix("custom."))
    }

    @Test func readsHintsBackFromNotes() {
        let notes = BriefingTemplate.builtIns[3].apply(to: Briefing()).notes
        #expect(BriefingTemplate.outlineHints(in: notes) == BriefingTemplate.builtIns[3].outlineHints)
        #expect(BriefingTemplate.outlineHints(in: "nur Notizen").isEmpty)
    }

    @Test func codableRoundTrip() throws {
        let template = BriefingTemplate.builtIns[2]
        let data = try JSONEncoder().encode([template])
        #expect(try JSONDecoder().decode([BriefingTemplate].self, from: data) == [template])
    }

    @Test func decodesWithMissingOptionalFields() throws {
        let json = #"{"id":"custom.x","name":"Alt","symbol":"star","topicPlaceholder":"","notesScaffold":"","mood":"sachlich","length":"kurz"}"#
        let template = try JSONDecoder().decode(BriefingTemplate.self, from: Data(json.utf8))
        #expect(template.outlineHints.isEmpty)
        #expect(template.category == nil)
        #expect(!template.isBuiltIn)
    }
}
