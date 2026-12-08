import Foundation
import Testing
@testable import KopfstimmeKit

@Suite("Core Blog-Funktionen & Einbettungen")
struct CoreSiteFeaturesTests {
    static func features(namespaces: [String] = ["wp/v2"], meta: [String]) throws -> WPSiteFeatures {
        let index = try JSONSerialization.data(withJSONObject: ["namespaces": namespaces])
        var metaProperties: [String: Any] = [:]
        for key in meta { metaProperties[key] = ["type": "string"] }
        let schema = try JSONSerialization.data(withJSONObject: [
            "schema": ["properties": ["title": ["type": "object"], "meta": ["type": "object", "properties": metaProperties]]],
        ])
        return try WPSiteFeatures.parse(index: index, postsSchema: schema)
    }

    @Test func parsesNamespacesFieldsAndMeta() throws {
        let f = try Self.features(namespaces: ["wp/v2", "jetpack/v4"], meta: ["advanced_seo_description"])
        #expect(f.namespaces == ["wp/v2", "jetpack/v4"])
        #expect(f.postFields == ["title", "meta"])
        #expect(f.postMetaKeys == ["advanced_seo_description"])
        #expect(f.hasJetpack)
    }

    @Test func jetpackSEOWhenNoPlugin() throws {
        let f = try Self.features(meta: ["advanced_seo_description", "jetpack_seo_html_title"])
        #expect(f.seoTarget == .jetpack)
        #expect(f.seoMeta(title: " Titel ", description: "Beschreibung") ==
            ["jetpack_seo_html_title": "Titel", "advanced_seo_description": "Beschreibung"])
        #expect(f.seoMeta(title: "", description: nil).isEmpty)
    }

    @Test func registeredYoastWinsOverJetpack() throws {
        let f = try Self.features(meta: ["advanced_seo_description", "_yoast_wpseo_metadesc", "_yoast_wpseo_title"])
        #expect(f.seoTarget == .yoast)
        #expect(f.seoMeta(title: "T", description: "D") == ["_yoast_wpseo_title": "T", "_yoast_wpseo_metadesc": "D"])
        #expect(f.unwritableSEOPlugin == nil)
    }

    @Test func installedButUnwritablePlugin() throws {
        let f = try Self.features(namespaces: ["wp/v2", "yoast/v1"], meta: [])
        #expect(f.seoTarget == .none)
        #expect(f.unwritableSEOPlugin == "Yoast SEO")
        #expect(f.seoMeta(title: "T", description: "D").isEmpty)
    }

    @Test func distributionOnlyForRegisteredKeys() throws {
        let both = try Self.features(meta: ["_jetpack_dont_email_post_to_subs", "_share_on_mastodon"])
        #expect(both.distributionMeta(PublishOptions(emailSubscribers: false, shareOnMastodon: true)) ==
            ["_jetpack_dont_email_post_to_subs": true, "_share_on_mastodon": "1"])
        #expect(both.distributionMeta(PublishOptions(emailSubscribers: true, shareOnMastodon: false)) ==
            ["_jetpack_dont_email_post_to_subs": false, "_share_on_mastodon": "0"])
        let none = try Self.features(meta: [])
        #expect(none.distributionMeta(PublishOptions()).isEmpty)
        #expect(!none.supportsNewsletter && !none.supportsMastodon)
    }

    @Test func metaWithBoolEncodes() throws {
        let payload = PostPayload(title: "T", content: "C", meta: ["_jetpack_dont_email_post_to_subs": true, "x": "y"])
        let json = try CoreTestSupport.json(try payload.requestBody())
        let meta = json["meta"] as? [String: Any]
        #expect(meta?["_jetpack_dont_email_post_to_subs"] as? Bool == true)
        #expect(meta?["x"] as? String == "y")
    }

    // MARK: Einbettungen

    @Test func youtubeLineBecomesEmbed() {
        let output = Gutenberg.blocks(fromMarkdown: "Vorher\n\nhttps://www.youtube.com/watch?v=abc&t=1\n\nNachher")
        #expect(output.contains("""
        <!-- wp:embed {"url":"https://www.youtube.com/watch?v=abc\\u0026t=1","type":"video","providerNameSlug":"youtube","responsive":true} -->
        <figure class="wp-block-embed is-type-video is-provider-youtube wp-block-embed-youtube"><div class="wp-block-embed__wrapper">
        https://www.youtube.com/watch?v=abc&amp;t=1
        </div></figure>
        <!-- /wp:embed -->
        """))
    }

    @Test func spotifyAndAngleBrackets() {
        let output = Gutenberg.blocks(fromMarkdown: "<https://open.spotify.com/episode/123>")
        #expect(output.contains("\"type\":\"rich\",\"providerNameSlug\":\"spotify\""))
    }

    @Test func unknownOrInlineLinksStayParagraphs() {
        #expect(Gutenberg.blocks(fromMarkdown: "https://kopfnotiz.de/post").hasPrefix("<!-- wp:paragraph -->"))
        #expect(Gutenberg.blocks(fromMarkdown: "Schau: https://youtu.be/abc").hasPrefix("<!-- wp:paragraph -->"))
        // Teil eines mehrzeiligen Absatzes → kein Embed
        #expect(!Gutenberg.blocks(fromMarkdown: "Text davor\nhttps://youtu.be/abc").contains("wp:embed"))
        #expect(!Gutenberg.blocks(fromMarkdown: "https://youtu.be/abc\nText danach").contains("wp:embed"))
        // http wird nicht eingebettet
        #expect(!Gutenberg.blocks(fromMarkdown: "http://youtu.be/abc").contains("wp:embed"))
    }
}
