import Foundation
import Testing
@testable import KopfstimmeKit

@Suite("Co-Autor – Sicherheit und Randfälle")
struct CoAuthorSafetyTests {

    // MARK: M5 – Einleitung nur entfernen, wenn sie nicht vom Autor stammt

    @Test func authorsOwnIntroLineSurvives() throws {
        let md = "Das ist mein Plan:\n\nErst zum Deich, dann zum Siel und zurück über die Felder bis nach Hause."
        let result = try StyleEngine.applyingResult(
            "Das ist mein Plan:\n\nErst zum Deich, dann zum Siel und zurück über die Felder, bis ich zu Hause bin.",
            to: md, focus: .whole, minimumRatio: 0.4)
        #expect(result.hasPrefix("Das ist mein Plan:"))
    }

    @Test func modelPreambleIsStillRemoved() {
        #expect(StyleEngine.cleanCoAuthor("Hier ist die Fassung:\n\nText.", original: "Text alt.") == "Text.")
        #expect(StyleEngine.cleanCoAuthor("Hier die Zutaten:\n- Mehl", original: "Hier die Zutaten:\n- Zucker")
                == "Hier die Zutaten:\n- Mehl")
    }

    // MARK: M6 – Bilder und Links

    @Test func imageReferencesMustSurvive() {
        let md = "Absatz eins ist hier.\n\n![Deich](kopfstimme-image://A1 \"Am Deich\")\n\nAbsatz zwei ist auch da und lang."
        #expect(throws: KopfstimmeError.self) {
            _ = try StyleEngine.applyingResult("Absatz eins ist hier.\n\nAbsatz zwei ist auch da und lang genug.",
                                               to: md, focus: .whole, minimumRatio: 0.4)
        }
        // Verschoben ist erlaubt.
        let moved = try? StyleEngine.applyingResult(
            "Absatz zwei ist auch da und lang.\n\n![Deich](kopfstimme-image://A1 \"Am Deich\")\n\nAbsatz eins ist hier.",
            to: md, focus: .whole, minimumRatio: 0.4)
        #expect(moved != nil)
    }

    @Test func newURLsAreRejectedUnlessKnown() throws {
        let md = "Ich war am Deich und es war schön, der Wind kam von Westen und roch nach Salz."
        #expect(throws: KopfstimmeError.self) {
            _ = try StyleEngine.applyingResult(
                "Ich war am Deich ![x](https://boese.example/p?q=geheim) und es war schön, der Wind kam von Westen.",
                to: md, focus: .whole, minimumRatio: 0.4)
        }
        // Aus den Notizen bekannte Links sind erlaubt.
        let ok = try StyleEngine.applyingResult(
            "Ich war am [Deich](https://deich.example/info) und es war schön, der Wind kam von Westen und roch nach Salz.",
            to: md, focus: .whole, minimumRatio: 0.4, allowedSources: ["Link: https://deich.example/info"])
        #expect(ok.contains("https://deich.example/info"))
    }

    @Test func newURLsHelper() {
        let found = CoAuthorSafety.newURLs(in: "Siehe https://a.example/x und [b](https://b.example)",
                                           comparedTo: ["https://a.example/x"])
        #expect(found == ["https://b.example"])
        #expect(CoAuthorSafety.imageReferences(in: "![a](kopfstimme-image://X) ![b](kopfstimme-image://Y \"t\")")
                == ["X", "Y"])
    }

    // MARK: M7 – CRLF

    @Test func crlfTitleLineIsSplitCorrectly() throws {
        let md = "# Titel\r\n\r\nDer alte Text ist hier und lang genug für die Prüfung der Länge."
        let result = try StyleEngine.applyingResult("Der neue Text ist hier und lang genug für die Prüfung der Länge.",
                                                    to: md, focus: .whole, minimumRatio: 0.4)
        #expect(result.hasPrefix("# Titel"))
        #expect(result.components(separatedBy: "Titel").count == 2)
        #expect(result.contains("Der neue Text"))
        #expect(!result.contains("Der alte Text"))
    }

    // MARK: M8 – mehrdeutige Markierung

    @Test func ambiguousPassageWithoutOffsetThrows() {
        let md = "Refrain.\n\nStrophe eins.\n\nRefrain.\n\nStrophe zwei."
        #expect(throws: KopfstimmeError.ambiguousPassage) {
            _ = try StyleEngine.applyingResult("Kehrvers.", to: md, focus: .passage("Refrain."), minimumRatio: 0.4)
        }
    }

    @Test func passageOffsetPicksTheRightOccurrence() throws {
        let md = "Refrain.\n\nStrophe eins.\n\nRefrain.\n\nStrophe zwei."
        let second = (md as NSString).range(of: "Refrain.", options: .backwards).location
        let result = try StyleEngine.applyingResult("Kehrvers.", to: md, focus: .passage("Refrain."),
                                                    passageOffset: second, minimumRatio: 0.4)
        #expect(result == "Refrain.\n\nStrophe eins.\n\nKehrvers.\n\nStrophe zwei.")
        let index = StyleEngine.insertionIndex(in: md, at: .passage("Refrain."), passageOffset: second)
        #expect(md[..<index].hasSuffix("Strophe eins.\n\nRefrain."))
    }

    @Test func contextCarriesPassageOffset() {
        let ctx = CoAuthorContext(markdown: "a", focus: .passage("a"), passageOffset: 0)
        #expect(ctx.passageOffset == 0)
    }

    // MARK: L5 – Schreibmarke mitten in einem Zeichen

    @Test func cursorInsideGraphemeRoundsDown() {
        let md = "Ich 👍🏽 mag das.\n\nZweiter Absatz."
        // Offset mitten im Emoji (UTF-16-Ersatzpaar).
        let inside = (md as NSString).range(of: "👍🏽").location + 1
        let index = StyleEngine.insertionIndex(in: md, at: .cursor(inside))
        #expect(md[..<index].hasSuffix("mag das."))
    }

    // MARK: L6 – Einfügemarke im Nutzertext

    @Test func markerInUserTextIsRemovedBeforePrompt() {
        let ctx = CoAuthorContext(markdown: "Text mit ⟦HIER⟧ drin.", focus: .cursor(4))
        let request = StyleEngine.integrateRequest("Gesagt.", into: ctx, dossier: nil)
        let prompt = request.messages.map { "\($0)" }.joined()
        #expect(prompt.components(separatedBy: "⟦HIER⟧").count - 1 == 1)
    }

    // MARK: Wortzählung mit frühem Abbruch

    @Test func wordCountUpToStopsEarly() {
        #expect(PublishCheck.wordCount("eins zwei drei vier", upTo: 2) == 2)
        #expect(PublishCheck.wordCount("eins  zwei\ndrei", upTo: 10) == 3)
        #expect(PublishCheck.wordCount("", upTo: 10) == 0)
    }
}
