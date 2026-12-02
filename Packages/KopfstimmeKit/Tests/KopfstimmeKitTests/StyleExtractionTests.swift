import Foundation
import Testing
@testable import KopfstimmeKit

private func props(_ schema: JSONValue?) -> [String: JSONValue] {
    guard case .object(let dict)? = schema, case .object(let p)? = dict["properties"] else { return [:] }
    return p
}

private func required(_ schema: JSONValue?) -> Set<String> {
    guard case .object(let dict)? = schema, case .array(let items)? = dict["required"] else { return [] }
    return Set(items.compactMap { if case .string(let s) = $0 { return s } else { return nil } })
}

private func systemText(_ request: MessagesRequest) -> String {
    request.system.compactMap { if case .text(let t, _) = $0 { return t } else { return nil } }.joined(separator: "\n")
}

private func userText(_ request: MessagesRequest) -> String {
    request.messages.flatMap(\.content)
        .compactMap { if case .text(let t, _) = $0 { return t } else { return nil } }
        .joined(separator: "\n")
}

/// Antwort-Body der Messages-API mit dem gegebenen Text.
private func messageBody(text: String, stopReason: String = "end_turn") throws -> Data {
    let object: [String: Any] = [
        "content": [["type": "text", "text": text]],
        "stop_reason": stopReason,
        "usage": ["input_tokens": 10, "output_tokens": 20]
    ]
    return try JSONSerialization.data(withJSONObject: object)
}

private func wireJSON(topic: String = "Neue Kopfhörer", notes: String = "- ANC hilft im Zug",
                      personalMoment: String = "", mood: String = "", length: String = "mittel",
                      links: [String] = [], category: String = "",
                      questions: [(String, String)] = []) throws -> String {
    let object: [String: Any] = [
        "topic": topic, "notes": notes, "personalMoment": personalMoment, "mood": mood, "length": length,
        "links": links, "category": category,
        "questions": questions.map { ["text": $0.0, "field": $0.1] }
    ]
    return String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
}

private func wire(_ json: String) throws -> BriefingExtractionWire {
    try JSONDecoder().decode(BriefingExtractionWire.self, from: Data(json.utf8))
}

private func mockEngine(host: String, log: CoreRequestLog? = nil,
                        reply: @escaping @Sendable () throws -> CoreMockURLProtocol.Reply) -> StyleEngine {
    CoreMockURLProtocol.register(host: host) { request, body in
        log?.append(request, body)
        return try reply()
    }
    let client = ClaudeClient(apiKey: "sk-test", session: CoreTestSupport.session(),
                              baseURL: URL(string: "https://\(host)")!, maxRetries: 0)
    return StyleEngine(client: client)
}

@Suite("Stil – Kopf ausleeren")
struct StyleExtractionTests {

    // MARK: Request

    @Test func requestUsesSonnetLowEffortWithoutDossier() {
        let request = StyleEngine.extractionRequest(thoughts: "Ähm, die neuen Kopfhörer, die sind echt gut.",
                                                    existing: Briefing(), categories: [])
        #expect(request.model == .sonnet)
        #expect(request.effort == .low)
        #expect(request.maxTokens == 16_000)
        #expect(request.tools.isEmpty)
        #expect(request.system.count == 1)
        #expect(!systemText(request).contains("Stil-Dossier"))
        #expect(request.system.allSatisfy { if case .text(_, let cache) = $0 { cache == nil } else { false } })
        #expect(userText(request).contains("die neuen Kopfhörer"))
    }

    @Test func schemaHasAllFieldsAndIsStrict() {
        let schema = StyleEngine.extractionRequest(thoughts: "x").jsonSchema
        let fields: Set<String> = ["topic", "notes", "personalMoment", "mood", "length", "links", "category", "questions"]
        #expect(Set(props(schema).keys) == fields)
        #expect(required(schema) == fields)
        guard case .object(let dict)? = schema else { Issue.record("kein Objekt"); return }
        #expect(dict["additionalProperties"] == .bool(false))

        let mood = props(schema)["mood"]
        #expect(mood == .object(["type": "string",
                                 "enum": .array((Mood.allCases.map(\.rawValue) + [""]).map { .string($0) })]))
        guard case .object(let questions)? = props(schema)["questions"] else { Issue.record("questions"); return }
        let item = questions["items"]
        #expect(required(item) == ["text", "field"])
        #expect(props(item)["field"] == .object(["type": "string", "enum": ["topic", "notes", "personalMoment"]]))
    }

    @Test func categoryIsEnumWithEmptyOption() {
        let withList = StyleEngine.extractionRequest(thoughts: "x", categories: ["Apple", " Smart Home ", "Apple", ""])
        #expect(props(withList.jsonSchema)["category"] == .object(["type": "string", "enum": ["Apple", "Smart Home", ""]]))
        #expect(userText(withList).contains("- Smart Home"))
        let free = StyleEngine.extractionRequest(thoughts: "x")
        #expect(props(free.jsonSchema)["category"] == .object(["type": "string"]))
    }

    @Test func requestEncodesOutputConfig() throws {
        let request = StyleEngine.extractionRequest(thoughts: "Gedanken")
        let json = try CoreTestSupport.json(JSONEncoder().encode(request))
        #expect(json["model"] as? String == ClaudeModel.sonnet.rawValue)
        let config = json["output_config"] as? [String: Any]
        #expect(config?["effort"] as? String == "low")
        #expect((config?["format"] as? [String: Any])?["type"] as? String == "json_schema")
        #expect(json["temperature"] == nil)
    }

    @Test func existingBriefingAndAttachmentsAreIncluded() {
        let existing = Briefing(topic: "Kopfhörer im Pendelalltag", notes: "- 299 Euro", category: "Apple")
        let image = BriefingAttachment(id: "img1", kind: .image(mediaType: "image/jpeg"), data: Data([1, 2]),
                                       caption: "Karton")
        let request = StyleEngine.extractionRequest(thoughts: "Noch was", existing: existing, attachments: [image])
        let text = userText(request)
        #expect(text.contains("Kopfhörer im Pendelalltag"))
        #expect(text.contains("- 299 Euro"))
        #expect(text.contains("Bild img1: Karton"))
        #expect(request.messages[0].content.contains(.image(data: Data([1, 2]), mediaType: "image/jpeg")))
    }

    // MARK: Prompt

    @Test func promptIsPersonaNeutral() {
        let request = StyleEngine.extractionRequest(thoughts: "Gedanken", existing: Briefing(personalMoment: "Freude"),
                                                    categories: ["Apple"])
        let all = systemText(request) + "\n" + userText(request)
        for forbidden in ["Patrick", "Rathjen", "kopfnotiz", "Kopfnotiz"] {
            #expect(!all.contains(forbidden), "fester Name im Prompt: \(forbidden)")
        }
        #expect(all.contains("der Autorin bzw. dem Autor"))
        #expect(all.contains("Erfinde nichts"))
        #expect(all.contains("höchstens 8 Wörtern"))
    }

    @Test func promptUsesAuthorProfile() {
        let author = AuthorProfile(authorName: "Anna Beispiel", blogName: "Annas Notizen")
        let task = systemText(StyleEngine.extractionRequest(thoughts: "x", author: author))
        #expect(task.contains("von Anna"))
        #expect(task.contains("„Annas Notizen“"))
        #expect(!task.contains("der Autorin bzw. dem Autor"))
    }

    // MARK: Beispiel-Gedanken (Prompt-Gegenprüfung)

    /// Realistische Eingaben: diktiert mit Füllwörtern, getippt mit Preis/URL, Mischung mit vorhandenem Briefing.
    static let sampleThoughts: [String] = [
        """
        Also ähm ich hab jetzt seit drei Wochen die Sony WH-1000XM6 und äh, ja, die sind im Zug echt der Wahnsinn, \
        also das ANC, ich hab im ICE nach Hamburg zum ersten Mal einfach geschlafen. Und die haben 449 Euro gekostet, \
        was eigentlich zu viel ist, aber ja. Ach so und der Akku, der Akku hält ewig, so 30 Stunden steht da. \
        Hat mich ehrlich gesagt bisschen emotional gemacht, dass Pendeln mal nicht nervt.
        """,
        """
        homekit update kaputt?? seit iOS 27.1 reagieren die eve-steckdosen nicht mehr, 3x neu angelernt, \
        nix. thread-netz zeigt 2 border router. forum: https://forum.example.com/t/eve-thread-27-1 \
        bin echt genervt, 40€ pro stück und jetzt deko
        """,
        """
        Noch was zum Thema: Der Lieferumfang war nur das Kabel, kein Netzteil. Und mein Sohn meinte, \
        die sehen aus wie Ohrenschützer, fand ich lustig.
        """
    ]

    @Test(arguments: StyleExtractionTests.sampleThoughts)
    func samplePromptContainsThoughtsVerbatim(thoughts: String) {
        let existing = Briefing(topic: "Kopfhörer im Pendelalltag", mood: .genervt, length: .lang)
        let request = StyleEngine.extractionRequest(thoughts: thoughts, existing: existing,
                                                    categories: ["Audio", "Smart Home", "Apple"])
        let user = userText(request)
        // Gedanken wörtlich (nur getrimmt) und in <gedanken> eingefasst.
        #expect(user.contains("<gedanken>\n\(thoughts.trimmingCharacters(in: .whitespacesAndNewlines))\n</gedanken>"))
        // Kategorienliste vollständig.
        #expect(user.contains("## Verfügbare Kategorien\n- Audio\n- Smart Home\n- Apple"))
        // Vorhandenes Briefing ja, Stimmung und Länge bewusst nicht (sonst spiegelt Claude den Standardwert).
        #expect(user.contains("**Thema:** Kopfhörer im Pendelalltag"))
        for leaked in ["Stimmung", "Ziellänge", "Genervt", "Wörter", existing.mood.promptHint] {
            #expect(!user.contains(leaked), "darf nicht im User-Prompt stehen: \(leaked)")
        }
        // Nichts Persona-Fixes, keine Floskel-Liste, kein Dossier.
        let all = systemText(request) + user
        #expect(!all.contains("Patrick") && !all.contains("kopfnotiz"))
        #expect(!all.contains("Stil-Dossier"))
    }

    @Test func samplePromptHasFieldRulesForDictation() {
        let task = systemText(StyleEngine.extractionRequest(thoughts: Self.sampleThoughts[0]))
        // Regeln, auf die es bei diktierten Gedanken ankommt.
        for rule in ["Füllwörtern", "wörtlich übernehmen", "Doppeltes zusammenfassen", "nichts Inhaltliches weglassen",
                     "Leer (\"\")", "nur URLs, die wörtlich in den Gedanken stehen", "0–3 kurze, konkrete Rückfragen",
                     "Du-Form", "Ergänze nur, was neu ist", "Du schreibst keinen Beitrag"] {
            #expect(task.contains(rule), "Regel fehlt: \(rule)")
        }
        for mood in Mood.allCases { #expect(task.contains("\"\(mood.rawValue)\"")) }
    }

    @Test func sampleWithURLKeepsOnlyRealLink() throws {
        let thoughts = Self.sampleThoughts[1]
        let result = try wire(wireJSON(links: ["https://forum.example.com/t/eve-thread-27-1", "https://www.evehome.com"]))
            .extraction(thoughts: thoughts, existing: Briefing(), categories: ["Smart Home"])
        #expect(result.briefing.links.map(\.absoluteString) == ["https://forum.example.com/t/eve-thread-27-1"])
    }

    // MARK: Nachbearbeitung

    @Test func inventedLinksAreDroppedAndDetectedLinksAdded() throws {
        let thoughts = "Hab das hier gelesen https://example.com/test und noch www.foo.de, sonst nix."
        let result = try wire(wireJSON(links: ["https://example.com/test", "https://erfunden.de/artikel", "kein link"]))
            .extraction(thoughts: thoughts, existing: Briefing(), categories: [])
        let links = result.briefing.links.map(\.absoluteString)
        #expect(links.contains("https://example.com/test"))
        #expect(!links.contains("https://erfunden.de/artikel"))
        #expect(links.contains { $0.contains("www.foo.de") })
        #expect(links.count == 2)
    }

    @Test func existingLinksStayWithoutDuplicates() throws {
        let existing = Briefing(links: [URL(string: "https://example.com/test/")!])
        let result = try wire(wireJSON(links: ["https://example.com/test"]))
            .extraction(thoughts: "siehe https://example.com/test", existing: existing, categories: [])
        #expect(result.briefing.links == [URL(string: "https://example.com/test/")!])
    }

    @Test func questionsAreLimitedToThree() throws {
        let qs = [("Was hat dich überrascht?", "personalMoment"), ("Wie teuer?", "notes"), ("Worum genau?", "topic"),
                  ("Seit wann?", "notes"), ("Und dann?", "notes")]
        let result = try wire(wireJSON(questions: qs)).extraction(thoughts: "x", existing: Briefing(), categories: [])
        #expect(result.questions.map(\.text) == ["Was hat dich überrascht?", "Wie teuer?", "Worum genau?"])
        #expect(result.questions.map(\.field) == [.personalMoment, .notes, .topic])
    }

    @Test func emptyAndDuplicateQuestionsAreSkipped() throws {
        let qs = [("  ", "notes"), ("Wie teuer?", "notes"), ("wie teuer", "notes"), ("Wann?", "unbekannt")]
        let result = try wire(wireJSON(questions: qs)).extraction(thoughts: "x", existing: Briefing(), categories: [])
        #expect(result.questions.map(\.text) == ["Wie teuer?", "Wann?"])
        #expect(result.questions.last?.field == .notes)
    }

    @Test func emptyMoodKeepsExistingMood() throws {
        let existing = Briefing(mood: .nostalgisch)
        let none = try wire(wireJSON(mood: "")).extraction(thoughts: "x", existing: existing, categories: [])
        #expect(none.moodDetected == false)
        #expect(none.briefing.mood == .nostalgisch)

        let detected = try wire(wireJSON(mood: "genervt")).extraction(thoughts: "x", existing: existing, categories: [])
        #expect(detected.moodDetected)
        #expect(detected.briefing.mood == .genervt)
    }

    @Test func existingFieldsWinAndNotesAreOnlyExtended() throws {
        let existing = Briefing(topic: "Mein Thema", notes: "- ANC hilft im Zug\n- Preis 299 Euro",
                                personalMoment: "Endlich Ruhe", mood: .sachlich, length: .lang,
                                category: "Audio")
        let json = try wireJSON(topic: "Anderes Thema",
                                notes: "- ANC hilft im Zug\n- Akku hält 30 Stunden\nUSB-C",
                                personalMoment: "Erfundenes Gefühl", length: "kurz", category: "Apple")
        let result = try wire(json).extraction(thoughts: "x", existing: existing, categories: ["Apple", "Audio"])
        #expect(result.briefing.topic == "Mein Thema")
        #expect(result.briefing.personalMoment == "Endlich Ruhe")
        #expect(result.briefing.category == "Audio")
        #expect(result.briefing.notes == "- ANC hilft im Zug\n- Preis 299 Euro\n- Akku hält 30 Stunden\n- USB-C")
        // Länge „kurz“ ist ein expliziter Hinweis aus den Gedanken.
        #expect(result.briefing.length == .kurz)
    }

    @Test func emptyExistingIsFilledFromProposal() throws {
        let json = try wireJSON(topic: "  Neue Kopfhörer ", notes: "ANC\n\n- Akku", personalMoment: "Hat mich gefreut",
                                length: "mittel", category: "apple")
        let result = try wire(json).extraction(thoughts: "x", existing: Briefing(length: .lang),
                                               categories: ["Apple"])
        #expect(result.briefing.topic == "Neue Kopfhörer")
        #expect(result.briefing.notes == "- ANC\n- Akku")
        #expect(result.briefing.personalMoment == "Hat mich gefreut")
        #expect(result.briefing.category == "Apple")
        // „mittel“ = kein Hinweis → vorhandene Länge bleibt.
        #expect(result.briefing.length == .lang)
    }

    @Test func unknownCategoryIsDropped() throws {
        let result = try wire(wireJSON(category: "Erfunden"))
            .extraction(thoughts: "x", existing: Briefing(), categories: ["Apple"])
        #expect(result.briefing.category == nil)
    }

    // MARK: Durchlauf über gemocktes URLProtocol

    @Test func fullRoundTripDecodesExtraction() async throws {
        let host = CoreTestSupport.uniqueHost("extract")
        let log = CoreRequestLog()
        let payload = try wireJSON(topic: "Neue Kopfhörer", notes: "- ANC hilft im Zug", personalMoment: "Endlich Ruhe",
                                   mood: "begeistert", links: ["https://example.com/a"], category: "Audio",
                                   questions: [("Was haben sie gekostet?", "notes")])
        let engine = mockEngine(host: host, log: log) {
            CoreMockURLProtocol.Reply(body: try messageBody(text: payload))
        }
        let result = try await engine.extractBriefing(from: "ähm also die Kopfhörer https://example.com/a, endlich Ruhe",
                                                      categories: ["Audio", "Apple"])
        #expect(result.briefing.topic == "Neue Kopfhörer")
        #expect(result.briefing.mood == .begeistert)
        #expect(result.moodDetected)
        #expect(result.briefing.links == [URL(string: "https://example.com/a")!])
        #expect(result.briefing.category == "Audio")
        #expect(result.questions.map(\.text) == ["Was haben sie gekostet?"])

        let entry = try #require(log.entries.first)
        #expect(log.entries.count == 1)
        #expect(entry.request.url?.path == "/v1/messages")
        let body = try CoreTestSupport.json(entry.body)
        #expect(body["model"] as? String == ClaudeModel.sonnet.rawValue)
    }

    @Test func maxTokensThrowsIncomplete() async throws {
        let host = CoreTestSupport.uniqueHost("extract-max")
        let engine = mockEngine(host: host) {
            CoreMockURLProtocol.Reply(body: try messageBody(text: #"{"topic":"Kopf"#, stopReason: "max_tokens"))
        }
        do {
            _ = try await engine.extractBriefing(from: "Gedanken")
            Issue.record("Fehler erwartet")
        } catch let error as KopfstimmeError {
            guard case .incomplete = error else { Issue.record("falscher Fehler: \(error)"); return }
        }
    }

    @Test func refusalThrowsRefusal() async throws {
        let host = CoreTestSupport.uniqueHost("extract-refusal")
        let engine = mockEngine(host: host) {
            CoreMockURLProtocol.Reply(body: Data(#"{"content":[],"stop_reason":"refusal","stop_details":{"type":"refusal","category":"c","explanation":"E"},"usage":{"input_tokens":1,"output_tokens":1}}"#.utf8))
        }
        await #expect(throws: KopfstimmeError.refusal(category: "c", explanation: "E")) {
            _ = try await engine.extractBriefing(from: "Gedanken")
        }
    }

    @Test func emptyThoughtsThrowWithoutRequest() async throws {
        let host = CoreTestSupport.uniqueHost("extract-empty")
        let log = CoreRequestLog()
        let engine = mockEngine(host: host, log: log) {
            CoreMockURLProtocol.Reply(body: try messageBody(text: "{}"))
        }
        for thoughts in ["", "   \n\t "] {
            await #expect(throws: KopfstimmeError.noThoughts) {
                _ = try await engine.extractBriefing(from: thoughts)
            }
        }
        #expect(log.entries.isEmpty)
        #expect(KopfstimmeError.noThoughts.errorDescription ==
                "Da steht noch nichts. Tipp oder sprich erst ein paar Gedanken ein.")
    }
}
