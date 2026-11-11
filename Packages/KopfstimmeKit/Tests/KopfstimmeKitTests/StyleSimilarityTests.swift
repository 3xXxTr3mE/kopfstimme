import Foundation
import Testing
@testable import KopfstimmeKit

@Suite("Stil – Ähnlichkeit & Tokenizer")
struct StyleSimilarityTests {

    @Test func tokenizerLowercasesKeepsUmlautsAndDropsStopwords() {
        let tokens = TextSimilarity.tokenize("Die GRÖSSTE Überraschung: Ärger mit dem iPhone 17 – und das Netzteil!")
        #expect(tokens.contains("grösste"))
        #expect(tokens.contains("überraschung"))
        #expect(tokens.contains("ärger"))
        #expect(tokens.contains("iphone"))
        #expect(tokens.contains("17"))
        #expect(!tokens.contains("die"))
        #expect(!tokens.contains("und"))
        #expect(!tokens.contains("mit"))
    }

    @Test func tokenizerHandlesDecomposedUmlauts() {
        let decomposed = "Gru\u{0308}n"   // "Grün" mit kombinierendem Trema
        #expect(TextSimilarity.tokenize(decomposed) == ["grün"])
    }

    @Test func cosineOfIdenticalVectorsIsOne() {
        let v = ["airpods": 2.0, "pro": 1.0]
        #expect(abs(TFIDFIndex.cosine(v, v) - 1) < 1e-9)
        #expect(TFIDFIndex.cosine(v, ["kochen": 1]) == 0)
        #expect(TFIDFIndex.cosine([:], v) == 0)
    }

    @Test func ranksTopicallyClosestDocumentFirst() {
        let docs = [
            TextSimilarity.Document(title: "Mein Lieblingsrezept für Lasagne", text: "Nudeln, Tomaten, Käse und viel Geduld im Ofen."),
            TextSimilarity.Document(title: "AirPods Pro 3 im Alltag", text: "Die AirPods sitzen gut, die Geräuschunterdrückung beeindruckt im Zug."),
            TextSimilarity.Document(title: "Philips Hue im Wohnzimmer", text: "Licht, Szenen und Automationen mit HomeKit.")
        ]
        let ranked = TextSimilarity.rank(queryTitle: "AirPods Pro", queryText: "Geräuschunterdrückung im Zug getestet", documents: docs)
        #expect(ranked.first?.index == 1)
        #expect(ranked.count == 3)
        #expect(ranked[0].score > ranked[1].score)
    }

    @Test func titleMatchesOutweighSingleBodyMention() {
        let docs = [
            TextSimilarity.Document(title: "Ein Abend auf dem Konzert", text: "Nebenbei hatte ich die Kamera dabei, dazu Bier und Musik."),
            TextSimilarity.Document(title: "Kamera-Liebe", text: "Ein Abend mit Bier und Musik auf dem Konzert.")
        ]
        let ranked = TextSimilarity.rank(queryTitle: "Kamera", queryText: "", documents: docs)
        #expect(ranked.first?.index == 1)
    }

    @Test func preferredCategoryGetsBoost() {
        let docs = [
            TextSimilarity.Document(title: "HomeKit Tipps", text: "Automationen für zuhause"),
            TextSimilarity.Document(title: "HomeKit Tipps", text: "Automationen für zuhause", preferredCategory: true)
        ]
        let ranked = TextSimilarity.rank(queryTitle: "HomeKit", queryText: "Automationen", documents: docs)
        #expect(ranked.first?.index == 1)
    }

    @Test func emptyDocumentsAreExcludedAndTiesKeepOrder() {
        let docs = [
            TextSimilarity.Document(title: "", text: "   "),
            TextSimilarity.Document(title: "Alpha", text: "eins"),
            TextSimilarity.Document(title: "Beta", text: "zwei")
        ]
        let ranked = TextSimilarity.rank(queryTitle: "", queryText: "", documents: docs)
        #expect(ranked.map(\.index) == [1, 2])
        #expect(ranked.allSatisfy { $0.score == 0 })
    }
}
