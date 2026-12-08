import Foundation
import Testing
@testable import KopfstimmeKit

@Suite("Reichweite – interne Links")
struct InternalLinkTests {

    static func post(_ id: Int, _ title: String, _ text: String, link: String? = nil) -> WPPost {
        WPPost(id: id, title: title, contentRaw: "<!-- wp:paragraph --><p>\(text)</p><!-- /wp:paragraph -->",
               link: URL(string: link ?? "https://blog.test/\(id)/"))
    }

    let corpus: [WPPost] = [
        post(1, "Meine neue Siebträgermaschine",
             "Die Siebträgermaschine steht jetzt in der Küche. Espresso, Milchschaum und Mühle im Alltag."),
        post(2, "Lasagne wie bei Oma", "Nudeln, Tomaten, Käse und viel Geduld im Ofen."),
        post(3, "HomeKit im Wohnzimmer", "Licht, Szenen und Automationen mit HomeKit und Philips Hue."),
        post(4, "Ohne Link", "Siebträgermaschine Espresso Mühle", link: nil)
    ]

    let markdown = """
    # Eine Woche Espresso

    Seit meine Siebträgermaschine in der Küche steht, trinke ich mehr Espresso als je zuvor.

    ## Die Mühle

    Die Mühle macht den Unterschied, und abends steuert HomeKit das Licht im Wohnzimmer.
    """

    // MARK: Vorschläge

    @Test func suggestsTopicallyMatchingPostsWithAnchor() throws {
        let result = InternalLinkSuggester.suggestions(for: markdown, title: "Eine Woche Espresso", corpus: corpus)
        let first = try #require(result.first)
        #expect(first.postID == 1)
        #expect(first.anchor.localizedCaseInsensitiveContains("Siebträgermaschine"))
        #expect(first.url.absoluteString == "https://blog.test/1/")
        #expect(!result.contains { $0.postID == 2 }, "Lasagne passt nicht")
        #expect(!result.contains { $0.postID == 4 }, "ohne Link nicht verlinkbar")
        // Ein Vorschlag je Ziel.
        #expect(Set(result.map(\.postID)).count == result.count)
    }

    @Test func anchorIsLiteralTextOutsideHeadings() {
        let result = InternalLinkSuggester.suggestions(for: markdown, title: nil, corpus: corpus)
        for s in result {
            #expect(markdown.contains(s.anchor))
            #expect(s.anchor != "Die Mühle", "Überschriften sind tabu")
            #expect(!s.anchor.hasPrefix(" ") && !s.anchor.hasSuffix(" "))
        }
    }

    @Test func excludesOwnPostAndAlreadyLinkedTargets() {
        let linked = markdown + "\n\nMehr dazu [hier](https://blog.test/1)."
        let result = InternalLinkSuggester.suggestions(for: linked, title: nil, corpus: corpus)
        #expect(!result.contains { $0.postID == 1 }, "schon verlinkt (ohne Schrägstrich am Ende)")
        let own = InternalLinkSuggester.suggestions(for: markdown, title: nil, corpus: corpus, excludingPostID: 1)
        #expect(!own.contains { $0.postID == 1 })
    }

    @Test func respectsLimitAndEmptyInputs() {
        #expect(InternalLinkSuggester.suggestions(for: markdown, title: nil, corpus: corpus, limit: 1).count <= 1)
        #expect(InternalLinkSuggester.suggestions(for: "", title: nil, corpus: corpus).isEmpty)
        #expect(InternalLinkSuggester.suggestions(for: markdown, title: nil, corpus: []).isEmpty)
        #expect(InternalLinkSuggester.suggestions(for: markdown, title: nil, corpus: corpus, limit: 0).isEmpty)
    }

    @Test func distinctAnchorsAcrossSuggestions() {
        let result = InternalLinkSuggester.suggestions(for: markdown, title: nil, corpus: corpus)
        #expect(Set(result.map { $0.anchor.lowercased() }).count == result.count)
    }

    @Test func linkedURLsAreNormalized() {
        let text = "Siehe [A](https://Blog.test/1/) und <https://blog.test/2> sowie https://blog.test/3/?x=1#top"
        let urls = InternalLinkSuggester.linkedURLKeys(in: text)
        #expect(urls.contains("blog.test/1"))
        #expect(urls.contains("blog.test/2"))
        #expect(urls.contains("blog.test/3"))
    }

    // MARK: Einfügen

    @Test func insertsLinkAtFirstEligibleOccurrence() throws {
        let suggestion = InternalLinkSuggestion(postID: 9, postTitle: "T", url: URL(string: "https://blog.test/9/")!,
                                                anchor: "Mühle", score: 1)
        let result = try #require(InternalLinkSuggester.insert(suggestion, into: markdown))
        // Überschrift „## Die Mühle“ bleibt unberührt, der Fließtext bekommt den Link.
        #expect(result.contains("## Die Mühle\n"))
        #expect(result.contains("Die [Mühle](https://blog.test/9/) macht den Unterschied"))
        #expect(result.components(separatedBy: "](https://blog.test/9/)").count == 2)
    }

    @Test func doesNotLinkInsideExistingLinksImagesOrCode() {
        let text = """
        ![Mühle im Licht](kopfstimme-image://abc)

        Ein [Mühle-Test](https://x.test) und `Mühle` im Code.

        ```
        Mühle
        ```
        """
        let suggestion = InternalLinkSuggestion(postID: 9, postTitle: "T", url: URL(string: "https://blog.test/9/")!,
                                                anchor: "Mühle", score: 1)
        #expect(InternalLinkSuggester.insert(suggestion, into: text) == nil)
    }

    @Test func insertRequiresWordBoundaries() throws {
        let text = "Die Kaffeemühle ist neu. Die Mühle auch."
        let suggestion = InternalLinkSuggestion(postID: 9, postTitle: "T", url: URL(string: "https://blog.test/9/")!,
                                                anchor: "Mühle", score: 1)
        let result = try #require(InternalLinkSuggester.insert(suggestion, into: text))
        #expect(result == "Die Kaffeemühle ist neu. Die [Mühle](https://blog.test/9/) auch.")
    }

    @Test func suggestedAnchorCanBeInserted() throws {
        let result = InternalLinkSuggester.suggestions(for: markdown, title: nil, corpus: corpus)
        let first = try #require(result.first)
        let inserted = try #require(InternalLinkSuggester.insert(first, into: markdown))
        #expect(inserted.contains("[\(first.anchor)](\(first.url.absoluteString))"))
        // Danach wird das Ziel nicht mehr vorgeschlagen.
        let again = InternalLinkSuggester.suggestions(for: inserted, title: nil, corpus: corpus)
        #expect(!again.contains { $0.postID == first.postID })
    }

    @Test func inflectedWordsStillMatch() {
        let corpus = [Self.post(7, "Kaffeemaschinen im Vergleich", "Fünf Kaffeemaschinen, viele Bohnen, ein Sieger.")]
        let text = "Meine Kaffeemaschine ist kaputt, die Bohnen liegen traurig herum."
        let result = InternalLinkSuggester.suggestions(for: text, title: nil, corpus: corpus)
        #expect(result.first?.anchor.contains("Kaffeemaschine") == true)
    }

    @Test func functionWordsAreNeverAnchors() {
        let corpus = [Self.post(5, "Bahnfahren als Schreibzeit", "Zwei Stunden im Zug."),
                      Self.post(6, "Warum mein Schreibtisch jetzt am Fenster steht", "Ein Umzug um drei Meter.")]
        let text = "Die Kamera steht im Regal, und als ich losgehe, ist es jetzt schon dunkel."
        let result = InternalLinkSuggester.suggestions(for: text, title: nil, corpus: corpus)
        #expect(result.isEmpty, "\(result.map(\.anchor))")
    }

    // MARK: Review-Befunde

    @Test func handlesCRLFText() throws {
        let crlf = markdown.replacingOccurrences(of: "\n", with: "\r\n")
        let lf = InternalLinkSuggester.suggestions(for: markdown, title: nil, corpus: corpus)
        #expect(InternalLinkSuggester.normalizeNewlines(crlf) == markdown)
        #expect(!lf.isEmpty)
        let result = InternalLinkSuggester.suggestions(for: crlf, title: nil, corpus: corpus)
        let first = try #require(result.first, "CRLF darf den Text nicht zur geschützten Überschriftzeile machen")
        #expect(first.postID == 1)
        let inserted = try #require(InternalLinkSuggester.insert(first, into: crlf))
        #expect(inserted.contains("[\(first.anchor)](https://blog.test/1/)"))
        #expect(!inserted.contains("## [") && !inserted.contains("# ["), "nicht in Überschriften")
    }

    @Test func anchorDoesNotCrossEmphasis() {
        let text = "Ich liebe meine **neue Siebträgermaschine** Espresso jeden Morgen."
        let result = InternalLinkSuggester.suggestions(for: text, title: nil, corpus: corpus)
        for s in result {
            #expect(!s.anchor.contains("*"), "Anker darf keine Markdown-Zeichen enthalten: \(s.anchor)")
            if let out = InternalLinkSuggester.insert(s, into: text) {
                #expect(!out.contains("*]") && !out.contains("[*"))
            }
        }
    }

    @Test func escapesParenthesesAndSpacesInURL() throws {
        let s = InternalLinkSuggestion(postID: 9, postTitle: "Klammer", url: URL(string: "https://blog.test/a_(b)/")!,
                                       anchor: "Espresso", score: 1)
        let out = try #require(InternalLinkSuggester.insert(s, into: "Mehr Espresso bitte."))
        #expect(out == "Mehr [Espresso](https://blog.test/a_%28b%29/) bitte.")
    }
}
