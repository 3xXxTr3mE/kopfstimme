import Foundation
import Testing
@testable import KopfstimmeKit

@Suite("Stil – Modelle, Texthelfer & Messwerte")
struct StyleModelTests {

    // MARK: Dossier

    @Test func dossierPromptTextIncludesLearnings() {
        let dossier = StyleDossier(markdown: "## Stimme & Haltung\nLocker.\n", learnings: ["Keine Emojis.", "  ", "Kurze Absätze."])
        #expect(dossier.promptText == """
        # Stil-Dossier
        ## Stimme & Haltung
        Locker.

        ## Gelernt aus Patricks Korrekturen
        - Keine Emojis.
        - Kurze Absätze.
        """)
    }

    @Test func dossierPromptTextWithoutLearningsHasNoLearningSection() {
        let text = StyleDossier(markdown: "## A\nB").promptText
        #expect(text == "# Stil-Dossier\n## A\nB")
        #expect(StyleDossier().promptText.contains("Noch kein Dossier"))
    }

    @Test func dossierRoundTripsThroughCodable() throws {
        let dossier = StyleDossier(markdown: "x", learnings: ["y"], examplePostIDs: [1, 2], version: 3,
                                   updatedAt: Date(timeIntervalSince1970: 1_000))
        let data = try JSONEncoder().encode(dossier)
        #expect(try JSONDecoder().decode(StyleDossier.self, from: data) == dossier)
    }

    // MARK: Enums

    @Test func quickRewriteLabelsAndSymbols() {
        #expect(QuickRewrite.allCases.map(\.label) == ["Emotionaler", "Kürzer", "Länger", "Selbstironischer", "Sachlicher", "Klarer"])
        #expect(QuickRewrite.allCases.map(\.symbol) == ["heart.fill", "scissors", "text.append", "face.smiling",
                                                        "list.bullet.clipboard", "sparkles"])
        for item in QuickRewrite.allCases {
            #expect(item.instruction.count > 40)
            #expect(item.id == item.rawValue)
        }
    }

    @Test func moodAndLengthBasics() {
        #expect(Mood.allCases.count == 6)
        #expect(Set(Mood.allCases.map(\.label)).count == 6)
        #expect(Mood.allCases.allSatisfy { !$0.symbol.isEmpty && !$0.promptHint.isEmpty })
        #expect(Mood.begeistert.label == "Begeistert")
        #expect(TargetLength.allCases.map(\.approxWords) == [500, 900, 1500])
        #expect(TargetLength.mittel.label == "Mittel")
    }

    // MARK: Texthelfer

    @Test func slugify() {
        #expect(TextTools.slugify("Über Größe & Ärger – iPhone 17 Pro!") == "ueber-groesse-und-aerger-iphone-17-pro")
        #expect(TextTools.slugify("  Café crème à la Möbelhaus  ") == "cafe-creme-a-la-moebelhaus")
        #expect(TextTools.slugify("---") == "")
        let long = TextTools.slugify(String(repeating: "wort ", count: 40))
        #expect(long.count <= 70)
        #expect(!long.hasSuffix("-"))
    }

    @Test func clampRespectsLimits() {
        #expect(TextTools.clamp("kurz", maxLength: 60) == "kurz")
        let clamped = TextTools.clamp("Das ist ein ziemlich langer Satz mit vielen Wörtern", maxLength: 20, ellipsis: true)
        #expect(clamped.count <= 20)
        #expect(clamped.hasSuffix("…"))
        #expect(clamped.hasPrefix("Das ist"))
    }

    @Test func sentenceAndWordCounts() {
        #expect(TextTools.sentenceCount("Hallo. Wie geht's? Gut!") == 3)
        #expect(TextTools.sentenceCount("Ohne Punkt am Ende") == 1)
        #expect(TextTools.sentenceCount("Wow!!! Echt?!") == 2)
        #expect(TextTools.wordCount("Ein – zwei   drei") == 3)
        #expect(TextTools.truncateWords("a b c d", maxWords: 2) == "a b […]")
    }

    @Test func cleanModelMarkdown() {
        #expect(TextTools.cleanModelMarkdown("```\n## A\n```") == "## A")
        #expect(TextTools.cleanModelMarkdown("# Titel\n\n## A", dropLeadingH1: true) == "## A")
        #expect(TextTools.cleanModelMarkdown("## A", dropLeadingH1: true) == "## A")
    }

    // MARK: Messwerte & Auswahl

    private func sample(_ id: Int, words: Int, daysAgo: Double, categories: [Int] = [1], headings: Int = 0) -> PostSample {
        let text = Array(repeating: "Wort", count: words).joined(separator: " ") + "."
        let html = String(repeating: "<h2>Ü</h2>", count: headings) + "<p>\(text)</p>"
        return PostSample(id: id, title: "Post \(id)", plainText: text, contentRaw: html,
                          date: Date(timeIntervalSince1970: 1_800_000_000 - daysAgo * 86_400), categories: categories)
    }

    @Test func metricsAreComputed() {
        let posts = [
            PostSample(id: 1, title: "A", plainText: "Ich finde das gut. Du auch? Super!",
                       contentRaw: "<h2>X</h2><p>Ich finde das gut.</p><p>Du auch? Super!</p>", date: nil, categories: []),
            PostSample(id: 2, title: "B", plainText: "Kurz – und knapp.", contentRaw: "<p>Kurz – und knapp.</p>",
                       date: nil, categories: [])
        ]
        let m = StyleMetrics.compute(posts)
        #expect(m.postCount == 2)
        #expect(m.avgWordsPerPost == 5)          // (7 + 3) / 2
        #expect(m.headingShare == 0.5)
        #expect(m.avgParagraphsPerPost == 1.5)
        #expect(m.avgSentenceLength == 10.0 / 4.0)
        #expect(m.exclamationsPer1000 == 100)    // 1 von 10 Wörtern
        #expect(m.questionsPer1000 == 100)
        #expect(m.dashesPer1000 == 100)
        #expect(m.ichPer1000 == 100)
        #expect(m.duPer1000 == 100)
        #expect(m.promptText.contains("Ø Satzlänge: 2,5 Wörter"))
        #expect(StyleMetrics.compute([]).postCount == 0)
    }

    @Test func dossierCorpusPrefersRecentAndDiverse() {
        var posts: [PostSample] = (0..<60).map { sample($0, words: 200, daysAgo: Double($0)) }
        posts.append(sample(100, words: 200, daysAgo: 500, categories: [9]))   // alt, aber neue Kategorie
        posts.append(sample(101, words: 10, daysAgo: 0, categories: [8]))     // zu kurz
        let chosen = PostSelection.dossierCorpus(posts, limit: 40).map { posts[$0].id }
        #expect(chosen.count == 40)
        #expect(chosen.contains(100))
        #expect(!chosen.contains(101))
        #expect(chosen.first == 0)
        #expect(chosen.last == 100)
    }

    @Test func examplePostsPreferLongWithHeadings() {
        let posts = [
            sample(1, words: 2000, daysAgo: 1),
            sample(2, words: 800, daysAgo: 2, headings: 3),
            sample(3, words: 1200, daysAgo: 3, headings: 2),
            sample(4, words: 600, daysAgo: 4, headings: 1),
            sample(5, words: 100, daysAgo: 0, headings: 5)
        ]
        #expect(PostSelection.examplePostIDs(posts) == [3, 2, 4])
    }
}
