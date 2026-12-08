import Foundation
import Testing
@testable import KopfstimmeKit

@Suite("Analyse – Vorschläge absatzweise prüfen")
struct SuggestionReviewTests {

    let original = """
    Heute war ich im Wald. Es war sehr sehr kalt.

    Der Hund lief vor. Ich hinterher.

    Am Ende gab es Tee.
    """

    let proposed = """
    Heute war ich im Wald. Es war eisig kalt.

    Der Hund lief vor. Ich hinterher.

    Am Ende gab es heißen Tee mit Honig.
    """

    @Test func allAcceptedYieldsProposedAndNoneYieldsOriginal() {
        let review = SuggestionReview(original: original, proposed: proposed)
        let all = Set(review.hunks.map(\.id))
        #expect(review.applying(accepted: all) == proposed)
        #expect(review.applying(accepted: []) == original)
    }

    @Test func changesAreGroupedPerParagraph() {
        let review = SuggestionReview(original: original, proposed: proposed)
        #expect(review.hunks.count == 2)
        #expect(review.hunks.map(\.paragraphIndex) == [0, 2])
        #expect(review.hunks[0].removed.contains("sehr"))
        #expect(review.hunks[0].inserted.contains("eisig"))
        #expect(review.hunks[1].inserted.contains("Honig"))
    }

    @Test func twoChangesInOneParagraphFormOneHunk() {
        let a = "Eins zwei drei vier fünf sechs.\n\nZweiter Absatz."
        let b = "Eins ZWEI drei vier fünf SECHS.\n\nZweiter Absatz."
        let review = SuggestionReview(original: a, proposed: b)
        #expect(review.hunks.count == 1)
        #expect(review.hunks[0].removed == "zwei drei vier fünf sechs.")
        #expect(review.hunks[0].inserted == "ZWEI drei vier fünf SECHS.")
        // Feine Darstellung bleibt wortweise.
        #expect(review.hunks[0].parts.contains { $0.kind == .equal && $0.text.contains("drei") })
        #expect(review.applying(accepted: [review.hunks[0].id]) == b)
    }

    @Test func subsetAppliesOnlyChosenParagraph() {
        let review = SuggestionReview(original: original, proposed: proposed)
        let onlyFirst = review.applying(accepted: [review.hunks[0].id])
        #expect(onlyFirst.contains("eisig kalt"))
        #expect(onlyFirst.contains("Am Ende gab es Tee."))
        let onlySecond = review.applying(accepted: [review.hunks[1].id])
        #expect(onlySecond.contains("sehr sehr kalt"))
        #expect(onlySecond.contains("Honig"))
    }

    @Test func identicalAndEmptyTexts() {
        #expect(SuggestionReview(original: "", proposed: "").hunks.isEmpty)
        #expect(SuggestionReview(original: original, proposed: original).hunks.isEmpty)
        #expect(SuggestionReview(original: original, proposed: original).applying(accepted: []) == original)

        let fromEmpty = SuggestionReview(original: "", proposed: "Neuer Text.")
        #expect(fromEmpty.hunks.count == 1)
        #expect(fromEmpty.applying(accepted: [0]) == "Neuer Text.")
        #expect(fromEmpty.applying(accepted: []) == "")
    }

    @Test func whitespaceOnlyChangesAreKeptExact() {
        // Ordnen ändert oft nur Absatzumbrüche – „nichts übernehmen“ muss trotzdem exakt das Original sein.
        let a = "Satz eins. Satz zwei. Satz drei."
        let b = "Satz eins.\n\nSatz zwei. Satz drei."
        let review = SuggestionReview(original: a, proposed: b)
        #expect(!review.hunks.isEmpty)
        #expect(review.applying(accepted: []) == a)
        #expect(review.applying(accepted: Set(review.hunks.map(\.id))) == b)
    }

    @Test func pureAppendAtEndIsOneHunk() {
        let a = "Erster Absatz.\n\nZweiter Absatz."
        let b = a + "\n\nNeu geschrieben, ganz frisch.\n\nNoch ein Absatz."
        let review = SuggestionReview(original: a, proposed: b)
        #expect(review.hunks.count == 1)
        #expect(review.hunks[0].removed.isEmpty)
        #expect(review.hunks[0].inserted.contains("Neu geschrieben"))
        #expect(review.applying(accepted: [review.hunks[0].id]) == b)
        #expect(review.applying(accepted: []) == a)
    }

    @Test func hugeRewriteBecomesSingleHunk() {
        let a = (0..<1_700).map { "alt\($0)" }.joined(separator: " ")
        let b = (0..<1_700).map { "neu\($0)" }.joined(separator: " ")
        let review = SuggestionReview(original: a, proposed: b)
        #expect(review.hunks.count == 1)
        #expect(review.applying(accepted: [review.hunks[0].id]) == b)
        #expect(review.applying(accepted: []) == a)
    }

    @Test func segmentsReconstructBothTexts() {
        let review = SuggestionReview(original: original, proposed: proposed)
        var old = ""
        var new = ""
        for segment in review.segments {
            switch segment {
            case .equal(let text): old += text; new += text
            case .change(let hunk): old += hunk.removed; new += hunk.inserted
            }
        }
        #expect(old == original)
        #expect(new == proposed)
    }

    @Test func idsAreSequentialAndUnique() {
        let review = SuggestionReview(original: original, proposed: proposed)
        #expect(review.hunks.map(\.id) == Array(0..<review.hunks.count))
    }

    @Test func removedParagraphIsOwnHunk() {
        let a = "Eins.\n\nZwei weg.\n\nDrei."
        let b = "Eins.\n\nDrei."
        let review = SuggestionReview(original: a, proposed: b)
        #expect(review.hunks.count == 1)
        #expect(review.hunks[0].inserted.isEmpty)
        #expect(review.applying(accepted: [0]) == b)
        #expect(review.applying(accepted: []) == a)
    }
}
