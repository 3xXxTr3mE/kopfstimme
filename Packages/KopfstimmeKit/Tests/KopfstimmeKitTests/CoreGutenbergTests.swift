import Foundation
import Testing
@testable import KopfstimmeKit

@Suite("Core Gutenberg")
struct CoreGutenbergTests {
    // MARK: Markdown → Blöcke

    @Test func paragraph() {
        #expect(Gutenberg.blocks(fromMarkdown: "Hallo Welt") ==
            "<!-- wp:paragraph -->\n<p>Hallo Welt</p>\n<!-- /wp:paragraph -->")
    }

    @Test func paragraphsAreSeparatedByBlankLine() {
        let output = Gutenberg.blocks(fromMarkdown: "Erster\nnoch erster\n\n\nZweiter")
        #expect(output == """
        <!-- wp:paragraph -->
        <p>Erster noch erster</p>
        <!-- /wp:paragraph -->

        <!-- wp:paragraph -->
        <p>Zweiter</p>
        <!-- /wp:paragraph -->
        """)
    }

    @Test func headings() {
        #expect(Gutenberg.blocks(fromMarkdown: "## Mein Abschnitt") ==
            "<!-- wp:heading -->\n<h2 class=\"wp-block-heading\">Mein Abschnitt</h2>\n<!-- /wp:heading -->")
        #expect(Gutenberg.blocks(fromMarkdown: "### Unterpunkt") ==
            "<!-- wp:heading {\"level\":3} -->\n<h3 class=\"wp-block-heading\">Unterpunkt</h3>\n<!-- /wp:heading -->")
        #expect(Gutenberg.blocks(fromMarkdown: "# Titel") ==
            "<!-- wp:heading -->\n<h2 class=\"wp-block-heading\">Titel</h2>\n<!-- /wp:heading -->")
    }

    @Test func unorderedList() {
        let output = Gutenberg.blocks(fromMarkdown: "- Eins\n- **Zwei**")
        #expect(output == """
        <!-- wp:list -->
        <ul class="wp-block-list"><!-- wp:list-item -->
        <li>Eins</li>
        <!-- /wp:list-item -->

        <!-- wp:list-item -->
        <li><strong>Zwei</strong></li>
        <!-- /wp:list-item --></ul>
        <!-- /wp:list -->
        """)
    }

    @Test func orderedList() {
        let output = Gutenberg.blocks(fromMarkdown: "1. Erst\n2. Dann")
        #expect(output == """
        <!-- wp:list {"ordered":true} -->
        <ol class="wp-block-list"><!-- wp:list-item -->
        <li>Erst</li>
        <!-- /wp:list-item -->

        <!-- wp:list-item -->
        <li>Dann</li>
        <!-- /wp:list-item --></ol>
        <!-- /wp:list -->
        """)
    }

    @Test func nestedList() {
        let output = Gutenberg.blocks(fromMarkdown: "- Oben\n  - Unten\n- Wieder oben")
        #expect(output == """
        <!-- wp:list -->
        <ul class="wp-block-list"><!-- wp:list-item -->
        <li>Oben<!-- wp:list -->
        <ul class="wp-block-list"><!-- wp:list-item -->
        <li>Unten</li>
        <!-- /wp:list-item --></ul>
        <!-- /wp:list --></li>
        <!-- /wp:list-item -->

        <!-- wp:list-item -->
        <li>Wieder oben</li>
        <!-- /wp:list-item --></ul>
        <!-- /wp:list -->
        """)
    }

    @Test func listInterruptsParagraphAndEndsAtBlankLine() {
        let output = Gutenberg.blocks(fromMarkdown: "Vorher:\n- A\n- B\n\nNachher")
        #expect(output.components(separatedBy: "<!-- wp:paragraph -->").count == 3)
        #expect(output.contains("<li>A</li>"))
        #expect(output.hasSuffix("<p>Nachher</p>\n<!-- /wp:paragraph -->"))
    }

    @Test func quote() {
        let output = Gutenberg.blocks(fromMarkdown: "> Ein Zitat\n> geht weiter")
        #expect(output == """
        <!-- wp:quote -->
        <blockquote class="wp-block-quote"><!-- wp:paragraph -->
        <p>Ein Zitat geht weiter</p>
        <!-- /wp:paragraph --></blockquote>
        <!-- /wp:quote -->
        """)
    }

    @Test func quoteWithTwoParagraphs() {
        let output = Gutenberg.blocks(fromMarkdown: "> Eins\n>\n> Zwei")
        #expect(output == """
        <!-- wp:quote -->
        <blockquote class="wp-block-quote"><!-- wp:paragraph -->
        <p>Eins</p>
        <!-- /wp:paragraph -->

        <!-- wp:paragraph -->
        <p>Zwei</p>
        <!-- /wp:paragraph --></blockquote>
        <!-- /wp:quote -->
        """)
    }

    @Test func codeBlockIsEscaped() {
        let output = Gutenberg.blocks(fromMarkdown: "```swift\nlet a = b < c && d\nprint(\"**nicht fett**\")\n```")
        #expect(output == """
        <!-- wp:code -->
        <pre class="wp-block-code"><code>let a = b &lt; c &amp;&amp; d
        print("**nicht fett**")</code></pre>
        <!-- /wp:code -->
        """)
    }

    @Test func separator() {
        for marker in ["---", "***", "* * *", "___"] {
            #expect(Gutenberg.blocks(fromMarkdown: marker) ==
                "<!-- wp:separator -->\n<hr class=\"wp-block-separator has-alpha-channel-opacity\"/>\n<!-- /wp:separator -->")
        }
    }

    @Test func imageWithMedia() {
        let media = ["att-1": WPMedia(id: 123, sourceURL: URL(string: "https://kopfnotiz.de/wp-content/uploads/a.jpg")!)]
        #expect(Gutenberg.blocks(fromMarkdown: "![Mein \"Bild\"](kopfstimme-image://att-1)", media: media) == """
        <!-- wp:image {"id":123,"sizeSlug":"large","linkDestination":"none"} -->
        <figure class="wp-block-image size-large"><img src="https://kopfnotiz.de/wp-content/uploads/a.jpg" alt="Mein &quot;Bild&quot;" class="wp-image-123"/></figure>
        <!-- /wp:image -->
        """)
    }

    @Test func imageWithCaption() {
        let media = ["att-1": WPMedia(id: 7, sourceURL: URL(string: "https://x.de/b.png")!)]
        let output = Gutenberg.blocks(fromMarkdown: "![Alt](kopfstimme-image://att-1 \"Am *Strand* & so\")", media: media)
        #expect(output == """
        <!-- wp:image {"id":7,"sizeSlug":"large","linkDestination":"none"} -->
        <figure class="wp-block-image size-large"><img src="https://x.de/b.png" alt="Alt" class="wp-image-7"/><figcaption class="wp-element-caption">Am <em>Strand</em> &amp; so</figcaption></figure>
        <!-- /wp:image -->
        """)
    }

    @Test func unknownImageIsDropped() {
        let output = Gutenberg.blocks(fromMarkdown: "Text\n\n![Alt](kopfstimme-image://fehlt)\n\nMehr")
        #expect(!output.contains("wp:image"))
        #expect(output.components(separatedBy: "<!-- wp:paragraph -->").count == 3)
    }

    @Test func inlineFormatting() {
        #expect(Gutenberg.inlineHTML(fromMarkdown: "**fett** und *kursiv* und _auch_ und `a<b`")
                == "<strong>fett</strong> und <em>kursiv</em> und <em>auch</em> und <code>a&lt;b</code>")
        #expect(Gutenberg.inlineHTML(fromMarkdown: "[kopfnotiz](https://kopfnotiz.de/?a=1&b=\"2\")")
                == "<a href=\"https://kopfnotiz.de/?a=1&amp;b=&quot;2&quot;\">kopfnotiz</a>")
        #expect(Gutenberg.inlineHTML(fromMarkdown: "snake_case_name & 3 * 4 < 5")
                == "snake_case_name &amp; 3 * 4 &lt; 5")
        #expect(Gutenberg.inlineHTML(fromMarkdown: "*kursiv mit **fett** drin*")
                == "<em>kursiv mit <strong>fett</strong> drin</em>")
        #expect(Gutenberg.inlineHTML(fromMarkdown: "[**fetter** Link](https://a.de)")
                == "<a href=\"https://a.de\"><strong>fetter</strong> Link</a>")
        #expect(Gutenberg.inlineHTML(fromMarkdown: "\\*kein kursiv\\*") == "*kein kursiv*")
    }

    @Test func fullDocument() {
        let markdown = """
        Einstieg mit **Wumms**.

        ## Abschnitt

        - Punkt
        - Noch einer

        ---

        > Zitat
        """
        let output = Gutenberg.blocks(fromMarkdown: markdown)
        for opener in ["<!-- wp:heading -->", "<!-- wp:list -->", "<!-- wp:separator -->", "<!-- wp:quote -->"] {
            #expect(output.contains("\n\n" + opener + "\n"))
        }
        #expect(output.hasPrefix("<!-- wp:paragraph -->"))
        #expect(output.hasSuffix("<!-- /wp:quote -->"))
    }

    // MARK: Blöcke → Markdown

    @Test func roundTrip() {
        let markdown = """
        Einstieg mit **Wumms** und [Link](https://a.de).

        ## Abschnitt

        ### Unterabschnitt

        - Punkt
        - Noch *einer*

        1. Erst
        2. Dann

        ---

        > Zitat

        ```
        let x = 1 < 2
        ```
        """
        let html = Gutenberg.blocks(fromMarkdown: markdown)
        #expect(Gutenberg.markdown(fromBlocks: html) == markdown)
    }

    @Test func markdownFromImageBlock() {
        let html = """
        <!-- wp:image {"id":7,"sizeSlug":"large","linkDestination":"none"} -->
        <figure class="wp-block-image size-large"><img src="https://x.de/b.png" alt="Alt &amp; mehr" class="wp-image-7"/><figcaption class="wp-element-caption">Am Strand</figcaption></figure>
        <!-- /wp:image -->
        """
        #expect(Gutenberg.markdown(fromBlocks: html) == "![Alt & mehr](https://x.de/b.png \"Am Strand\")")
    }

    @Test func markdownFromClassicHTML() {
        let html = "<p>Hallo&nbsp;<em>du</em></p><ul><li>a<ul><li>b</li></ul></li><li>c</li></ul>"
        #expect(Gutenberg.markdown(fromBlocks: html) == "Hallo *du*\n\n- a\n  - b\n- c")
    }

    // MARK: Klartext

    @Test func plainTextFromBlocks() {
        let html = """
        <!-- wp:heading -->
        <h2 class="wp-block-heading">Überschrift &amp; mehr</h2>
        <!-- /wp:heading -->

        <!-- wp:paragraph -->
        <p>Ein   <strong>fetter</strong>
        Satz&#8230;</p>
        <!-- /wp:paragraph -->

        <!-- wp:list -->
        <ul class="wp-block-list"><!-- wp:list-item -->
        <li>Eins</li>
        <!-- /wp:list-item -->

        <!-- wp:list-item -->
        <li>Zwei</li>
        <!-- /wp:list-item --></ul>
        <!-- /wp:list -->
        """
        #expect(Gutenberg.plainText(fromHTML: html) == "Überschrift & mehr\n\nEin fetter\nSatz…\n\nEins\n\nZwei")
    }

    @Test func plainTextInlineAndBreaks() {
        #expect(Gutenberg.plainText(fromHTML: "<p>a<br>b</p><p>c</p>") == "a\nb\n\nc")
        #expect(Gutenberg.plainText(fromHTML: "") == "")
    }

    @Test func linkSchemesAreFiltered() {
        #expect(Gutenberg.inlineHTML(fromMarkdown: "[a](https://x.de)") == "<a href=\"https://x.de\">a</a>")
        #expect(Gutenberg.inlineHTML(fromMarkdown: "[a](http://x.de)") == "<a href=\"http://x.de\">a</a>")
        #expect(Gutenberg.inlineHTML(fromMarkdown: "[Mail](mailto:hi@x.de)") == "<a href=\"mailto:hi@x.de\">Mail</a>")
        #expect(Gutenberg.inlineHTML(fromMarkdown: "[oben](#top)") == "<a href=\"#top\">oben</a>")
        #expect(Gutenberg.inlineHTML(fromMarkdown: "[rel](/ueber-mich)") == "<a href=\"/ueber-mich\">rel</a>")
        #expect(Gutenberg.inlineHTML(fromMarkdown: "[böse](JavaScript:alert)") == "böse")
        #expect(Gutenberg.inlineHTML(fromMarkdown: "[x](data:text/html;base64,AAAA)") == "x")
        #expect(Gutenberg.inlineHTML(fromMarkdown: "[x](vbscript:msgbox)") == "x")
        #expect(InlineRenderer.isSafeLinkTarget("java\tscript:alert(1)") == false)
        #expect(InlineRenderer.isSafeLinkTarget("seite.html"))
        #expect(InlineRenderer.isSafeLinkTarget("//cdn.x.de/a"))
    }
}
