import Foundation
import Testing
@testable import KopfstimmeKit

@Suite("Prüfung vor dem Senden")
struct CorePublishCheckTests {
    /// Ein Entwurf ohne Befunde; einzelne Tests verändern genau ein Feld.
    private func check(title: String = "Ein guter Titel",
                       meta: String = "Kurze Beschreibung für Suchmaschinen.",
                       excerpt: String = "Ein Satz für die Übersicht.",
                       slug: String = "ein-guter-titel",
                       slugIsLocked: Bool = false,
                       categoryCount: Int = 1,
                       markdown: String = "Hallo Welt mit [Link](https://example.com).",
                       images: [String] = [],
                       withAlt: Set<String> = [],
                       targetWords: Int? = nil) -> [PublishIssue] {
        PublishCheck.issues(title: title, metaDescription: meta, excerpt: excerpt, slug: slug,
                            slugIsLocked: slugIsLocked, categoryCount: categoryCount, markdown: markdown,
                            imageAttachmentIDs: images, attachmentIDsWithAltText: withAlt,
                            targetWords: targetWords)
    }

    private func kinds(_ issues: [PublishIssue]) -> Set<PublishIssue.Kind> { Set(issues.map(\.kind)) }

    @Test func cleanDraftHasNoIssues() {
        #expect(check().isEmpty)
    }

    @Test func titleChecks() {
        #expect(kinds(check(title: "  ")) == [.titleEmpty])
        #expect(kinds(check(title: String(repeating: "a", count: 61))) == [.titleTooLong])
        #expect(check(title: String(repeating: "ä", count: 60)).isEmpty)
    }

    @Test func metaExcerptCategory() {
        #expect(kinds(check(meta: "")) == [.metaDescriptionEmpty])
        #expect(kinds(check(meta: String(repeating: "x", count: 156))) == [.metaDescriptionTooLong])
        #expect(check(meta: String(repeating: "x", count: 155)).isEmpty)
        #expect(kinds(check(excerpt: "\n")) == [.excerptEmpty])
        #expect(kinds(check(categoryCount: 0)) == [.noCategory])
    }

    @Test func slugChecksOnlyWhileUnlocked() {
        #expect(kinds(check(slug: "über-uns")) == [.slugInvalid])
        #expect(kinds(check(slug: "Grosse-Sache")) == [.slugInvalid])
        #expect(kinds(check(slug: "mit leerzeichen")) == [.slugInvalid])
        #expect(kinds(check(slug: String(repeating: "a", count: 76))) == [.slugTooLong])
        #expect(check(slug: "Über Uns", slugIsLocked: true).isEmpty)
        #expect(check(slug: "").isEmpty)
    }

    @Test func imagesWithoutAltText() {
        let markdown = "Text\n\n![](kopfstimme-image://a)\n\n![Ein Hund](kopfstimme-image://b \"Bildunterschrift\")"
        let issues = check(markdown: markdown, images: ["a", "b", "c"], withAlt: ["c"])
        // a: weder Anhang- noch Markdown-Alt; b: Alt im Markdown; c: Alt am Anhang.
        let alt = issues.first { $0.kind == .imageWithoutAltText }
        #expect(alt?.message == "Ein Bild hat noch keinen Alt-Text.")
        #expect(alt?.severity == .warning)
        #expect(kinds(check(markdown: markdown, images: ["a", "b"], withAlt: [])).contains(.imageWithoutAltText))
        #expect(check(markdown: markdown, images: ["a", "b"], withAlt: ["a"]).isEmpty)
    }

    @Test func missingImageReference() {
        let markdown = "![Alt](kopfstimme-image://weg) und ![Alt](kopfstimme-image://da)"
        let issues = check(markdown: markdown, images: ["da"], withAlt: ["da"])
        #expect(kinds(issues) == [.missingImageReference])
        #expect(PublishCheck.imageReferences(in: markdown).map(\.id) == ["weg", "da"])
    }

    @Test func insecureLinks() {
        #expect(kinds(check(markdown: "Siehe [hier](http://example.com) und <HTTP://foo.de>.")) == [.insecureLink])
        #expect(PublishCheck.insecureLinkCount(in: "[a](http://a.de) http://b.de https://c.de") == 2)
        #expect(PublishCheck.insecureLinkCount(in: "https://sicher.de") == 0)
    }

    @Test func wordCountTolerance() {
        let words = { (n: Int) in Array(repeating: "wort", count: n).joined(separator: " ") }
        #expect(check(markdown: words(130), targetWords: 100).isEmpty)
        #expect(check(markdown: words(70), targetWords: 100).isEmpty)
        let long = check(markdown: words(131), targetWords: 100)
        #expect(kinds(long) == [.wordCountOffTarget])
        #expect(long.first?.message.contains("länger") == true)
        #expect(check(markdown: words(69), targetWords: 100).first?.message.contains("kürzer") == true)
        #expect(check(markdown: words(5), targetWords: nil).isEmpty)
    }

    @Test func warningsComeFirst() {
        let issues = check(title: "", meta: "", slug: "Ä")
        #expect(issues.map(\.severity) == [.warning, .warning, .hint])
        #expect(issues.map(\.kind) == [.titleEmpty, .slugInvalid, .metaDescriptionEmpty])
    }

    @Test func readingMinutes() {
        #expect(PublishCheck.readingMinutes(words: 0) == 0)
        #expect(PublishCheck.readingMinutes(words: 1) == 1)
        #expect(PublishCheck.readingMinutes(words: 200) == 1)
        #expect(PublishCheck.readingMinutes(words: 201) == 2)
        #expect(PublishCheck.readingMinutes(words: 800) == 4)
    }
}
