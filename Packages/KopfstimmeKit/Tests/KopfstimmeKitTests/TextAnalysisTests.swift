import Foundation
import Testing
@testable import KopfstimmeKit

@Suite("Analyse – Lesbarkeit")
struct TextAnalysisTests {

    // MARK: Klartext aus Markdown

    @Test("Überschriften, Bilder, Links und Hervorhebungen werden entfernt")
    func plainTextStripsMarkdown() {
        let markdown = """
        # Titel des Posts

        Ein **fetter** Satz mit [Link](https://example.com) und `Code`.

        ![Alt-Text](kopfstimme-image://abc "Unterschrift")

        > Ein Zitat steht hier.

        - Erster Punkt
        - Zweiter Punkt
        """
        let plain = TextAnalysis.plainText(fromMarkdown: markdown)
        #expect(!plain.contains("Titel des Posts"))
        #expect(!plain.contains("**"))
        #expect(!plain.contains("https://"))
        #expect(!plain.contains("Alt-Text"))
        #expect(!plain.contains("kopfstimme-image"))
        #expect(plain.contains("Ein fetter Satz mit Link und Code."))
        #expect(plain.contains("Ein Zitat steht hier."))
        #expect(plain.contains("Erster Punkt"))
        #expect(!plain.contains("- Erster"))
    }

    @Test("Code-Blöcke und HTML-Tags zählen nicht mit")
    func plainTextDropsCodeAndHTML() {
        let markdown = """
        Vorher.

        ```
        let x = 1
        ```

        <figure>Nachher</figure> geht es weiter.
        """
        let plain = TextAnalysis.plainText(fromMarkdown: markdown)
        #expect(!plain.contains("let x"))
        #expect(!plain.contains("<figure>"))
        #expect(plain.contains("Nachher geht es weiter."))
    }

    // MARK: Silben

    @Test("Silben über Vokalgruppen, Umlaute und Diphthonge", arguments: [
        ("Haus", 1), ("Hause", 2), ("Bäume", 2), ("Sonne", 2), ("Blog", 1),
        ("Leiter", 2), ("Lesbarkeit", 3), ("Mädchen", 2), ("Fußball", 2), ("Rhythmus", 2), ("Sie", 1)
    ])
    func syllables(word: String, expected: Int) {
        #expect(TextAnalysis.syllables(in: word) == expected)
    }

    @Test("Jedes Wort hat mindestens eine Silbe")
    func syllablesMinimumOne() {
        #expect(TextAnalysis.syllables(in: "Psst") == 1)
        #expect(TextAnalysis.syllables(in: "42") == 1)
    }

    // MARK: Sätze

    @Test("Satzende nach Jahreszahl und Einzelbuchstabe trennt, Ordnungszahl und z. B. nicht")
    func sentenceEndsAfterNumbersAndLetters() {
        #expect(TextAnalysis.sentences(in: "Das war 2024. Dann kam der Winter.").count == 2)
        #expect(TextAnalysis.sentences(in: "Ich nehme Vitamin C. Dann geht es los.").count == 2)
        #expect(TextAnalysis.sentences(in: "Ich mag Vitamin A. Das hilft.").count == 2)
        #expect(TextAnalysis.sentences(in: "Es war am 3. Dezember so kalt.").count == 1)
        #expect(TextAnalysis.sentences(in: "Am 24. dachte ich daran.").count == 1)
        #expect(TextAnalysis.sentences(in: "Nimm z. B. hier die Kamera.").count == 1)
        #expect(TextAnalysis.sentences(in: "Das heißt d. h. alles und u. a. mehr, s. o. steht es.").count == 1)
        #expect(TextAnalysis.sentences(in: "Nimm z.B. hier die Kamera.").count == 1)
        #expect(TextAnalysis.sentences(in: "Es waren 12. Danach kamen mehr.").count == 2)
        #expect(TextAnalysis.sentences(in: "Das war so. Dann ging es weiter.").count == 2)
    }

    @Test("Sätze werden an Satzzeichen getrennt, Abkürzungen nicht")
    func sentenceSplitting() {
        let text = "Das ist z. B. ein Satz. Und noch einer! Wirklich? Am 3. Dezember ging es los … Ende"
        let sentences = TextAnalysis.sentences(in: text)
        #expect(sentences.count == 5)
        #expect(sentences.first == "Das ist z. B. ein Satz.")
        #expect(sentences.last == "Ende")
    }

    @Test("Listenpunkte und Absätze sind eigene Sätze")
    func listItemsAreSentences() {
        let analysis = TextAnalysis.analyze(markdown: "Einleitung ohne Punkt\n\n- Erstens\n- Zweitens\n\nSchluss.")
        #expect(analysis.sentenceCount == 4)
        #expect(analysis.paragraphCount == 3)
    }

    // MARK: Kennzahlen

    @Test("Leerer Text ergibt Nullwerte und keinen Index")
    func emptyText() {
        let analysis = TextAnalysis.analyze(markdown: "   \n\n# Nur Überschrift\n")
        #expect(analysis.wordCount == 0)
        #expect(analysis.sentenceCount == 0)
        #expect(analysis.readingMinutes == 0)
        #expect(analysis.fleschScore == nil)
        #expect(analysis.level == nil)
        #expect(analysis.isEmpty)
    }

    @Test("Wörter, Lesezeit wie PublishCheck")
    func wordsAndReadingTime() {
        let text = Array(repeating: "Wort", count: 401).joined(separator: " ") + "."
        let analysis = TextAnalysis.analyze(markdown: text)
        #expect(analysis.wordCount == 401)
        #expect(analysis.readingMinutes == PublishCheck.readingMinutes(words: 401))
        #expect(analysis.readingMinutes == 3)
    }

    @Test("Kurze, einfache Sätze sind leicht")
    func easyText() {
        let analysis = TextAnalysis.analyze(markdown: "Der Hund bellt. Die Sonne scheint. Ich bin froh. Wir gehen raus.")
        let score = try! #require(analysis.fleschScore)
        #expect(score > 80)
        #expect(analysis.level == .easy || analysis.level == .veryEasy)
    }

    @Test("Lange Schachtelsätze mit langen Wörtern sind schwer")
    func hardText() {
        let text = """
        Die Implementierungsverantwortlichkeiten der Organisationseinheiten bezüglich infrastruktureller \
        Digitalisierungsmaßnahmen erfordern eine kontinuierliche Kommunikationsbereitschaft sämtlicher \
        Projektbeteiligten hinsichtlich ressortübergreifender Abstimmungsprozesse und Verwaltungsvereinbarungen.
        """
        let analysis = TextAnalysis.analyze(markdown: text)
        let score = try! #require(analysis.fleschScore)
        #expect(score < 30)
        #expect(analysis.level == .veryHard)
    }

    @Test("Index wird auf 0…100 begrenzt")
    func scoreClamped() {
        let easy = TextAnalysis.analyze(markdown: "Ja. Nein. Gut. So.")
        #expect(easy.fleschScore! <= 100)
    }

    @Test("Stufen nach Amstad", arguments: [
        (95.0, TextAnalysis.Level.veryEasy), (85.0, .easy), (75.0, .fairlyEasy), (65.0, .standard),
        (55.0, .fairlyHard), (40.0, .hard), (10.0, .veryHard)
    ])
    func levels(score: Double, level: TextAnalysis.Level) {
        #expect(TextAnalysis.Level(score: score) == level)
    }

    @Test("Stufen haben deutsche Namen")
    func levelLabels() {
        for level in TextAnalysis.Level.allCases { #expect(!level.label.isEmpty) }
        #expect(TextAnalysis.Level.veryHard.label == "sehr schwer")
    }

    // MARK: Befunde

    @Test("Sätze über 25 Wörter werden gemeldet")
    func longSentences() {
        let long = Array(repeating: "lang", count: 30).joined(separator: " ") + "."
        let analysis = TextAnalysis.analyze(markdown: "Kurz ist gut. \(long) Noch ein kurzer Satz.")
        #expect(analysis.longSentences.count == 1)
        #expect(analysis.longSentences.first?.wordCount == 30)
        #expect(analysis.longSentences.first?.text.hasPrefix("lang lang") == true)
    }

    @Test("Füllwörter werden gezählt, häufigste zuerst")
    func fillerWords() {
        let analysis = TextAnalysis.analyze(markdown: "Das ist eigentlich halt so. Eigentlich wollte ich halt nur eigentlich schlafen. Quasi.")
        #expect(analysis.fillerWords.first == .init(word: "eigentlich", count: 3))
        #expect(analysis.fillerWords.contains(.init(word: "halt", count: 2)))
        #expect(analysis.fillerWords.contains(.init(word: "quasi", count: 1)))
        #expect(analysis.fillerCount == 6)
    }

    @Test("Wortwiederholungen in der Nähe, Stoppwörter zählen nicht")
    func repetitions() {
        let text = "Der Garten ist schön. Im Garten blüht es. Mein Garten ist mein Stolz. Nicht nicht nicht."
        let analysis = TextAnalysis.analyze(markdown: text)
        #expect(analysis.repetitions.contains(.init(word: "garten", count: 3)))
        #expect(!analysis.repetitions.contains { $0.word == "nicht" })
    }

    @Test("Weit auseinander stehende Wiederholungen sind keine")
    func distantRepetitionsIgnored() {
        let filler = Array(repeating: "Und dann kam etwas anderes dazu.", count: 30).joined(separator: " ")
        let text = "Der Garten. \(filler) Der Garten. \(filler) Der Garten."
        let analysis = TextAnalysis.analyze(markdown: text)
        #expect(!analysis.repetitions.contains { $0.word == "garten" })
    }

    @Test("Passiv wird grob erkannt")
    func passive() {
        let analysis = TextAnalysis.analyze(markdown: "Der Kuchen wurde gebacken. Ich backe einen Kuchen. Das Haus wird gebaut. Es ist schön.")
        #expect(analysis.passiveSentences.count == 2)
        #expect(analysis.passiveSentences.first == "Der Kuchen wurde gebacken.")
    }

    @Test("Durchschnittliche Satzlänge")
    func averageSentenceLength() {
        let analysis = TextAnalysis.analyze(markdown: "Eins zwei drei. Vier fünf.")
        #expect(analysis.averageSentenceLength == 2.5)
    }
}

@Suite("Analyse – Wort-Diff")
struct TextDiffTests {

    private func rebuild(_ segments: [TextDiff.Segment], keeping kinds: Set<TextDiff.Segment.Kind>) -> String {
        segments.filter { kinds.contains($0.kind) }.map(\.text).joined()
    }

    @Test("Gleiche Texte ergeben ein einziges gleiches Segment")
    func identical() {
        let segments = TextDiff.diff(from: "Hallo Welt", to: "Hallo Welt")
        #expect(segments == [.init(kind: .equal, text: "Hallo Welt")])
        #expect(TextDiff.summary(of: segments).isEmpty)
    }

    @Test("Eingefügtes Wort")
    func insertion() {
        let segments = TextDiff.diff(from: "Ich mag Tee.", to: "Ich mag grünen Tee.")
        #expect(segments.contains(.init(kind: .inserted, text: "grünen ")))
        #expect(rebuild(segments, keeping: [.equal, .inserted]) == "Ich mag grünen Tee.")
        let summary = TextDiff.summary(of: segments)
        #expect(summary.insertedWords == 1)
        #expect(summary.removedWords == 0)
    }

    @Test("Ersetztes Wort: alt entfernt, neu eingefügt")
    func replacement() {
        let old = "Der Hund schläft heute."
        let new = "Der Kater schläft heute."
        let segments = TextDiff.diff(from: old, to: new)
        #expect(rebuild(segments, keeping: [.equal, .inserted]) == new)
        #expect(rebuild(segments, keeping: [.equal, .removed]).replacingOccurrences(of: " ", with: "")
                == old.replacingOccurrences(of: " ", with: ""))
        let summary = TextDiff.summary(of: segments)
        #expect(summary.insertedWords == 1)
        #expect(summary.removedWords == 1)
    }

    @Test("Zeilenumbrüche bleiben im neuen Text erhalten")
    func whitespacePreserved() {
        let old = "Absatz eins.\n\nAbsatz zwei."
        let new = "Absatz eins.\n\nAbsatz zwei, länger.\n\nDrei."
        let segments = TextDiff.diff(from: old, to: new)
        #expect(rebuild(segments, keeping: [.equal, .inserted]) == new)
    }

    @Test("Leerer alter Text: alles eingefügt")
    func fromEmpty() {
        let segments = TextDiff.diff(from: "", to: "Neu hier")
        #expect(segments == [.init(kind: .inserted, text: "Neu hier")])
        #expect(TextDiff.summary(of: segments).insertedWords == 2)
    }

    @Test("Alles gelöscht")
    func toEmpty() {
        let segments = TextDiff.diff(from: "Weg damit", to: "")
        #expect(segments == [.init(kind: .removed, text: "Weg damit")])
        #expect(TextDiff.summary(of: segments).removedWords == 2)
    }

    @Test("Benachbarte Segmente gleicher Art werden zusammengefasst")
    func merged() {
        let segments = TextDiff.diff(from: "a b c", to: "x y z")
        let kinds = segments.map(\.kind)
        for pair in zip(kinds, kinds.dropFirst()) { #expect(pair.0 != pair.1) }
    }

    @Test("Lange Texte bleiben korrekt und schnell")
    func longTexts() {
        let words = (0..<3000).map { "wort\($0)" }
        let old = words.joined(separator: " ")
        var changed = words
        for index in stride(from: 0, to: 3000, by: 50) { changed[index] = "neu\(index)" }
        let new = changed.joined(separator: " ")
        let start = Date()
        let segments = TextDiff.diff(from: old, to: new)
        #expect(Date().timeIntervalSince(start) < 2)
        #expect(rebuild(segments, keeping: [.equal, .inserted]) == new)
        let summary = TextDiff.summary(of: segments)
        #expect(summary.insertedWords == 60)
        #expect(summary.removedWords == 60)
    }

    @Test("Komplett verschiedene lange Texte fallen auf Ersetzen zurück")
    func totallyDifferent() {
        let old = (0..<2000).map { "a\($0)" }.joined(separator: " ")
        let new = (0..<2000).map { "b\($0)" }.joined(separator: " ")
        let segments = TextDiff.diff(from: old, to: new)
        #expect(rebuild(segments, keeping: [.equal, .inserted]) == new)
        #expect(TextDiff.summary(of: segments).removedWords == 2000)
    }
}
