import Foundation
import Testing
@testable import KopfstimmeKit

/// Texte aller .text-Blöcke.
private func texts(_ blocks: [ContentBlock]) -> [String] {
    blocks.compactMap { block -> String? in
        if case .text(let s, _) = block { return s }
        return nil
    }
}

private func caches(_ blocks: [ContentBlock]) -> [CacheControl?] {
    blocks.compactMap { block -> CacheControl?? in
        if case .text(_, let cache) = block { return .some(cache) }
        return nil
    }
}

private func imageCount(_ blocks: [ContentBlock]) -> Int {
    blocks.filter { if case .image = $0 { return true } else { return false } }.count
}

private func pdfCount(_ blocks: [ContentBlock]) -> Int {
    blocks.filter { if case .pdf = $0 { return true } else { return false } }.count
}

@Suite("Stil – Prompt-Aufbau")
struct StylePromptTests {

    let dossier = StyleDossier(markdown: "## Stimme & Haltung\nPatrick schreibt wie ein guter Kumpel.",
                               learnings: ["Keine Ausrufezeichen am Absatzende."])
    let examples = [ExampleText(title: "Mein Jahr mit dem iPad", text: "Ich gebe es zu: Ich wollte es gar nicht kaufen.")]
    let briefing = Briefing(topic: "AirPods Pro 3 nach drei Monaten",
                            notes: "Akku hält ca. 6 h, ANC super im ICE",
                            personalMoment: "Erstes Mal im Zug eingeschlafen",
                            mood: .nostalgisch, length: .lang,
                            links: [URL(string: "https://example.com/airpods")!],
                            category: "Apple")
    let outline = Outline(title: "Endlich Ruhe", hook: "Ich bin im ICE eingeschlafen.",
                          sections: [.init(heading: "Stille auf Schienen", points: ["ANC im ICE (Briefing)"])],
                          closing: "Würde ich wieder kaufen.")
    let attachments = [
        BriefingAttachment(id: "img1", kind: .image(mediaType: "image/jpeg"), data: Data([1, 2, 3]), caption: "AirPods im Case"),
        BriefingAttachment(id: "doc1", kind: .pdf, data: Data([4, 5]), caption: "Datenblatt")
    ]

    @Test func systemBlocksContainDossierExamplesAndCacheBreakpoints() {
        let author = AuthorProfile(authorName: "Patrick Rathjen", blogName: "kopfnotiz.de",
                                   blogDescription: "Für Technik, die im Kopf bleibt")
        let blocks = Prompts.systemBlocks(dossier: dossier, examples: examples, task: "AUFGABE", author: author)
        let t = texts(blocks)
        #expect(blocks.count == 3)
        #expect(t[0].contains("Patrick schreibt wie ein guter Kumpel."))
        #expect(t[0].contains("## Gelernt aus eigenen Korrekturen"))
        #expect(t[0].contains("kopfnotiz.de"))
        #expect(t[0].contains("Patrick Rathjen"))
        #expect(t[0].contains("Für Technik, die im Kopf bleibt"))
        #expect(t[1].contains("Mein Jahr mit dem iPad"))
        #expect(t[1].contains("Ich wollte es gar nicht kaufen."))
        #expect(t[2] == "AUFGABE")
        let c = caches(blocks)
        #expect(c[0] == .ephemeral1h)
        #expect(c[1] == .ephemeral1h)
        #expect(c[2] == nil)
    }

    @Test func systemBlocksWithoutExamplesSkipExampleBlock() {
        let blocks = Prompts.systemBlocks(dossier: dossier, examples: [], task: "X")
        #expect(blocks.count == 2)
    }

    @Test func draftRequestAssemblesEverything() {
        let req = StyleEngine.draftRequest(for: briefing, outline: outline, attachments: attachments,
                                           dossier: dossier, examples: examples)
        #expect(req.model == .sonnet)
        #expect(req.maxTokens == MessagesRequest.defaultStreamingMaxTokens)
        #expect(req.effort == .high)
        #expect(req.jsonSchema == nil)
        #expect(req.tools.isEmpty)

        let system = texts(req.system).joined(separator: "\n")
        #expect(system.contains("Patrick schreibt wie ein guter Kumpel."))
        #expect(system.contains("Mein Jahr mit dem iPad"))
        #expect(system.contains("Erfinde nichts"))
        #expect(system.contains("[TODO:"))
        #expect(system.contains("kopfstimme-image://<ID>"))
        #expect(system.contains("ohne Titelzeile"))
        for phrase in Prompts.forbiddenPhrases {
            #expect(system.contains(phrase))
        }

        let blocks = req.messages[0].content
        let user = texts(blocks).joined(separator: "\n")
        #expect(req.messages[0].role == .user)
        #expect(user.contains("AirPods Pro 3 nach drei Monaten"))
        #expect(user.contains("Erstes Mal im Zug eingeschlafen"))
        #expect(user.contains("Nostalgisch"))
        #expect(user.contains(Mood.nostalgisch.promptHint))
        #expect(user.contains("1500 Wörter"))
        #expect(user.contains("Stille auf Schienen"))
        #expect(user.contains("Bild img1: AirPods im Case"))
        #expect(imageCount(blocks) == 1)
        #expect(pdfCount(blocks) == 0)   // PDFs nur in Gliederung/Kritik
    }

    @Test func neutralProfileHasNoHardcodedPersona() {
        let neutral = AuthorProfile.neutral
        var all = Prompts.systemBlocks(dossier: StyleDossier(), examples: examples, task: Prompts.draftTask(neutral),
                                       author: neutral).compactMap { block -> String? in
            if case .text(let s, _) = block { return s }
            return nil
        }
        all += [Prompts.outlineTask(neutral), Prompts.critiqueTask(neutral), Prompts.metadataTask(neutral),
                Prompts.rewriteTask(neutral), Prompts.learningsTask(neutral), Prompts.about(neutral),
                Prompts.dossierSystem, Prompts.materialSystem, Prompts.briefingText(briefing)]
        all += QuickRewrite.allCases.map(\.instruction) + Mood.allCases.map(\.promptHint)
        for text in all {
            #expect(!text.contains("Patrick"))
            #expect(!text.contains("kopfnotiz"))
        }
        #expect(Prompts.about(neutral).contains("die Autorin bzw. den Autor"))
    }

    @Test func noRequestSendsSamplingParameters() throws {
        let requests = [
            StyleEngine.draftRequest(for: briefing, outline: outline, attachments: [], dossier: dossier, examples: []),
            StyleEngine.outlineRequest(for: briefing, materialNotes: "", attachments: [], dossier: dossier, examples: []),
            StyleEngine.critiqueRequest(markdown: "Text", briefing: briefing, attachments: [], dossier: dossier),
            StyleEngine.metadataRequest(for: "Text", attachments: [], categories: []),
            StyleEngine.rewriteRequest(passage: "Text", instruction: "kürzer", context: "", dossier: dossier),
            StyleEngine.learningsRequest(original: "a", edited: "b", dossier: dossier),
        ]
        for request in requests {
            let data = try JSONEncoder().encode(request)
            let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(!json.keys.contains("temperature"))
            let config = try #require(json["output_config"] as? [String: Any])
            #expect(config["effort"] != nil)
            #expect(request.maxTokens >= 8_000)
        }
    }

    @Test func forbiddenPhraseListIsSubstantial() {
        #expect(Prompts.forbiddenPhrases.count >= 15)
        #expect(Set(Prompts.forbiddenPhrases).count == Prompts.forbiddenPhrases.count)
    }

    @Test func materialRequestUsesWebFetchWithoutSchema() throws {
        let req = try #require(StyleEngine.materialRequest(for: briefing))
        #expect(req.model == .sonnet)
        #expect(req.tools.count == 1)
        #expect(req.jsonSchema == nil)
        #expect(texts(req.messages[0].content).joined().contains("https://example.com/airpods"))
        #expect(StyleEngine.materialRequest(for: Briefing(topic: "Ohne Links")) == nil)
    }

    @Test func outlineRequestIsStructuredWithoutTools() {
        let req = StyleEngine.outlineRequest(for: briefing, materialNotes: "- Preis 249 € (Quelle: https://example.com/airpods)",
                                             attachments: attachments, dossier: dossier, examples: examples)
        #expect(req.model == .sonnet)
        #expect(req.tools.isEmpty)
        #expect(req.jsonSchema == StyleSchemas.outline)
        let blocks = req.messages[0].content
        let user = texts(blocks).joined(separator: "\n")
        #expect(user.contains("Material-Notizen"))
        #expect(user.contains("249 €"))
        #expect(user.contains("4–7 Abschnitten"))
        #expect(user.contains("PDF doc1: Datenblatt"))
        #expect(imageCount(blocks) == 1)
        #expect(pdfCount(blocks) == 1)
        // gleiche Präfix-Blöcke wie der Entwurf → Cache-Treffer
        let draft = StyleEngine.draftRequest(for: briefing, outline: outline, attachments: attachments,
                                             dossier: dossier, examples: examples)
        #expect(Array(req.system.prefix(2)) == Array(draft.system.prefix(2)))
    }

    @Test func critiqueRequestCarriesMaterialAndSchema() {
        let req = StyleEngine.critiqueRequest(markdown: "## Hallo\nText", briefing: briefing,
                                              attachments: attachments, dossier: dossier)
        #expect(req.model == .opus)
        #expect(req.jsonSchema == StyleSchemas.critique)
        let user = texts(req.messages[0].content).joined(separator: "\n")
        #expect(user.contains("## Entwurf\n## Hallo\nText"))
        #expect(user.contains("Erstes Mal im Zug eingeschlafen"))
        #expect(texts(req.system).joined().contains("stimme"))
        #expect(pdfCount(req.messages[0].content) == 1)
    }

    @Test func metadataRequestUsesHaikuAndCategoryEnum() {
        let req = StyleEngine.metadataRequest(for: "Text", attachments: attachments, categories: ["Apple", "Smart Home"])
        #expect(req.model == .haiku)
        #expect(req.jsonSchema == StyleSchemas.metadata(categories: ["Apple", "Smart Home"]))
        let user = texts(req.messages[0].content).joined(separator: "\n")
        #expect(user.contains("- Apple"))
        #expect(user.contains("- img1: AirPods im Case"))
        #expect(!user.contains("doc1"))
    }

    @Test func rewriteAndLearningsRequests() {
        let rw = StyleEngine.rewriteRequest(passage: "Das war gut.", instruction: QuickRewrite.kuerzer.instruction,
                                            context: "Davor. Danach.", dossier: dossier)
        #expect(rw.model == .sonnet)
        let rwUser = texts(rw.messages[0].content).joined()
        #expect(rwUser.contains("<passage>\nDas war gut.\n</passage>"))
        #expect(rwUser.contains(QuickRewrite.kuerzer.instruction))

        let ln = StyleEngine.learningsRequest(original: "A", edited: "B", dossier: dossier)
        #expect(ln.model == .opus)
        #expect(ln.jsonSchema == StyleSchemas.learnings)
        #expect(texts(ln.system).joined().contains("Keine Ausrufezeichen am Absatzende."))
    }

    @Test func cleanRewriteStripsFencesAndTags() {
        #expect(StyleEngine.cleanRewrite("```markdown\nNeu.\n```") == "Neu.")
        #expect(StyleEngine.cleanRewrite("<passage>\nNeu.\n</passage>") == "Neu.")
    }

    @Test func briefingTextMarksMissingFields() {
        let text = Prompts.briefingText(Briefing(topic: "Nur ein Thema"))
        #expect(text.contains("(keine Angabe)"))
        #expect(!text.contains("**Links:**"))
        #expect(!text.contains("**Kategorie:**"))
    }

    @Test func headingAndCaptionExtraction() {
        let html = """
        <!-- wp:heading --><h2 class="wp-block-heading">Warum ich <em>schwach</em> wurde</h2><!-- /wp:heading -->
        <figure class="wp-block-image"><img src="x.jpg"/><figcaption>Mein Schreibtisch</figcaption></figure>
        """
        #expect(StyleEngine.headings(in: html).count == 1)
        #expect(StyleEngine.headings(in: html).first?.contains("schwach") == true)
        #expect(StyleEngine.captions(in: html).count == 1)
    }
}
