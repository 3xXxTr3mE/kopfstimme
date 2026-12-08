import Testing
@testable import KopfstimmeKit

@Suite("Reifestufen")
struct MaturityTests {
    private func classify(published: Bool = false, scheduled: Bool = false, planned: Bool = false,
                          inWP: Bool = false, title: Bool = false, words: Int = 0) -> Maturity {
        Maturity.classify(isPublished: published, isScheduled: scheduled, isPlanned: planned,
                          isInWordPress: inWP, hasTitle: title, wordCount: words)
    }

    @Test func leererTextIstNotiz() {
        #expect(classify() == .note)
        #expect(classify(title: true, words: 79) == .note)
    }

    @Test func abAchtzigWoertenInArbeit() {
        #expect(classify(words: 80) == .inProgress)
        #expect(classify(words: 500) == .inProgress)   // ohne Titel nicht bereit
        #expect(classify(title: true, words: 299) == .inProgress)
    }

    @Test func titelUndDreihundertWoerterSindBereit() {
        #expect(classify(title: true, words: 300) == .ready)
    }

    @Test func wordPressEntwurfIstBereit() {
        #expect(classify(inWP: true) == .ready)
        #expect(classify(inWP: true, words: 10) == .ready)
    }

    @Test func geplantSchlaegtBereit() {
        #expect(classify(scheduled: true, inWP: true, title: true, words: 900) == .scheduled)
        #expect(classify(planned: true) == .scheduled)
        #expect(classify(planned: true, title: true, words: 400) == .scheduled)
    }

    @Test func onlineSchlaegtAlles() {
        #expect(classify(published: true, scheduled: true, planned: true, inWP: true, title: true, words: 1000) == .online)
        #expect(classify(published: true) == .online)
    }

    @Test func reihenfolgeUndBeschriftung() {
        #expect(Maturity.allCases == [.note, .inProgress, .ready, .scheduled, .online])
        #expect(Maturity.note < Maturity.online)
        #expect(Maturity.inProgress < Maturity.ready)
        #expect(Maturity.allCases.map(\.label) == ["Notiz", "In Arbeit", "Bereit", "Geplant", "Online"])
        #expect(Maturity.allCases.allSatisfy { !$0.symbol.isEmpty })
    }

    @Test func schwellenSindOeffentlich() {
        #expect(Maturity.inProgressWordCount == 80)
        #expect(Maturity.readyWordCount == 300)
    }
}
