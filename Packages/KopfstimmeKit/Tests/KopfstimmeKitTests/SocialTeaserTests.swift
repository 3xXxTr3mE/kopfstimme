import Foundation
import Testing
@testable import KopfstimmeKit

@Suite("Reichweite – Social-Teaser")
struct SocialTeaserTests {

    let url = URL(string: "https://kopfnotiz.de/2026/12/kaffeemaschine-im-test/")!

    // MARK: Zeichen zählen

    @Test func countsGraphemesNotScalars() {
        // „👨‍👩‍👧“ ist ein Graphem aus mehreren Unicode-Skalaren, „ä“ zerlegt ebenfalls nur eins.
        #expect(SocialLimits.length(of: "👨‍👩‍👧 a\u{0308}", for: .bluesky) == 3)
    }

    @Test func mastodonCountsCodepoints() {
        // Familien-Emoji: ein Graphem, aber 7 Codepoints (4 Personen + 3 ZWJ) – Mastodons Zähler sieht 7.
        let family = "👨‍👩‍👧‍👦"
        #expect(SocialLimits.length(of: family, for: .bluesky) == 1)
        #expect(SocialLimits.length(of: family, for: .mastodon) == 7)
        #expect(SocialLimits.length(of: "\(family) \(url.absoluteString)", for: .mastodon) == 7 + 1 + 23)
    }

    @Test func shortenRespectsMastodonCodepoints() {
        let family = "👨‍👩‍👧‍👦"
        let text = String(repeating: "\(family) ", count: 100)   // 100 Grapheme-Paare, 800 Codepoints
        let short = SocialLimits.shorten(text, toFit: 100, for: .mastodon)
        #expect(SocialLimits.length(of: short, for: .mastodon) <= 100)
        #expect(!short.isEmpty)
    }

    @Test func mastodonCountsEveryURLAsTwentyThree() {
        let text = "Neu im Blog: \(url.absoluteString)"
        #expect(SocialLimits.length(of: text, for: .mastodon) == "Neu im Blog: ".count + 23)
        // Bluesky zählt den Link voll.
        #expect(SocialLimits.length(of: text, for: .bluesky) == text.count)
    }

    @Test func mastodonCountsPlaceholderLikeALink() {
        let text = "Neu im Blog: \(SocialLimits.linkPlaceholder)"
        #expect(SocialLimits.length(of: text, for: .mastodon) == "Neu im Blog: ".count + 23)
    }

    @Test func limitsPerChannel() {
        #expect(SocialChannel.mastodon.limit == 500)
        #expect(SocialChannel.bluesky.limit == 300)
        #expect(SocialChannel.instagram.limit == 2_200)
        #expect(SocialChannel.newsletter.limit == nil)
        #expect(SocialLimits.isWithinLimit(String(repeating: "a", count: 300), for: .bluesky))
        #expect(!SocialLimits.isWithinLimit(String(repeating: "a", count: 301), for: .bluesky))
        #expect(SocialLimits.isWithinLimit(String(repeating: "a", count: 10_000), for: .newsletter))
    }

    // MARK: Kürzen

    @Test func shortenKeepsShortTextUntouched() {
        #expect(SocialLimits.shorten("Kurz und gut.", toFit: 100) == "Kurz und gut.")
    }

    @Test func shortenPrefersSentenceBoundary() {
        let text = "Der erste Satz ist hier. Der zweite Satz ist deutlich länger und passt nicht mehr hinein."
        let short = SocialLimits.shorten(text, toFit: 40)
        #expect(short == "Der erste Satz ist hier.")
    }

    @Test func shortenCutsAtWordWithEllipsis() {
        let text = "Einwortsatzohneende aber mit sehr vielen weiteren Wörtern dahinter die nicht passen"
        let short = SocialLimits.shorten(text, toFit: 30)
        #expect(short.count <= 30)
        #expect(short.hasSuffix("…"))
        #expect(!short.contains("  "))
        #expect(short.hasPrefix("Einwortsatzohneende aber"))
    }

    // MARK: Zusammensetzen

    @Test func composeMastodonAddsLinkAndHashtags() {
        let wire = SocialTeasersWire(mastodon: "Ich habe eine Woche lang Espresso gezogen.",
                                     bluesky: "Eine Woche Espresso.",
                                     instagram: "Eine Woche Espresso, ein Fazit.",
                                     newsletter: "Diese Woche gab es Kaffee. Viel Kaffee.",
                                     hashtags: ["#Kaffee", "Espresso", "kaffee", "Barista Life", "Test", "Siebträger"])
        let teasers = wire.teasers(url: url)
        #expect(teasers.mastodon.contains(url.absoluteString))
        #expect(teasers.mastodon.hasPrefix("Ich habe eine Woche lang Espresso gezogen."))
        // Höchstens vier, ohne Dubletten, Leerzeichen entfernt, mit #.
        let tags = teasers.mastodon.split(whereSeparator: \.isWhitespace).filter { $0.hasPrefix("#") }
        #expect(tags.count == 4)
        #expect(tags.contains("#BaristaLife"))
        #expect(Set(tags.map { $0.lowercased() }).count == tags.count)
        #expect(teasers.bluesky.hasSuffix(url.absoluteString))
        #expect(!teasers.instagram.contains("https://"))
        #expect(teasers.instagram.contains("#Kaffee"))
        #expect(teasers.newsletter == "Diese Woche gab es Kaffee. Viel Kaffee.")
    }

    @Test func composeUsesPlaceholderWithoutURL() {
        let wire = SocialTeasersWire(mastodon: "A", bluesky: "B", instagram: "C", newsletter: "D", hashtags: [])
        let teasers = wire.teasers(url: nil)
        #expect(teasers.mastodon.contains(SocialLimits.linkPlaceholder))
        #expect(teasers.bluesky.contains(SocialLimits.linkPlaceholder))
        #expect(teasers.hasPlaceholder)
        let filled = teasers.fillingLink(url)
        #expect(!filled.hasPlaceholder)
        #expect(filled.mastodon.contains(url.absoluteString))
    }

    @Test func composeShortensOverlongBodies() {
        let long = String(repeating: "Wort ", count: 200) + "Ende."
        let wire = SocialTeasersWire(mastodon: long, bluesky: long, instagram: long, newsletter: long,
                                     hashtags: ["Kaffee", "Espresso"])
        let teasers = wire.teasers(url: url)
        #expect(SocialLimits.isWithinLimit(teasers.mastodon, for: .mastodon))
        #expect(SocialLimits.isWithinLimit(teasers.bluesky, for: .bluesky))
        #expect(SocialLimits.isWithinLimit(teasers.instagram, for: .instagram))
        #expect(teasers.bluesky.hasSuffix(url.absoluteString))
    }

    @Test func subscriptReadsAndWritesChannels() {
        var teasers = SocialTeasers(mastodon: "m", bluesky: "b", instagram: "i", newsletter: "n")
        #expect(teasers[.instagram] == "i")
        teasers[.bluesky] = "neu"
        #expect(teasers.bluesky == "neu")
    }

    // MARK: Request

    @Test func requestUsesSonnetDossierCacheAndSchema() throws {
        let dossier = StyleDossier(markdown: "Locker, ironisch.")
        let request = StyleEngine.socialTeasersRequest(markdown: "# Titel\n\nText", title: "Kaffee im Test",
                                                       dossier: dossier, author: .neutral)
        #expect(request.model == .sonnet)
        #expect(request.jsonSchema == StyleSchemas.socialTeasers)
        // Erster Block identisch zum Schreiben → Cache-Treffer.
        let expected = Prompts.systemBlocks(dossier: dossier, examples: [], task: "x", author: .neutral).first
        #expect(request.system.first == expected)
        let json = try CoreTestSupport.json(try JSONEncoder().encode(request))
        let messages = try #require(json["messages"] as? [[String: Any]])
        let text = String(describing: messages)
        #expect(text.contains("Kaffee im Test"))
    }

    @Test func socialSchemaIsStrict() {
        guard case .object(let schema) = StyleSchemas.socialTeasers,
              case .object(let props) = schema["properties"] else {
            Issue.record("kein Objekt-Schema"); return
        }
        #expect(Set(props.keys) == ["mastodon", "bluesky", "instagram", "newsletter", "hashtags"])
        #expect(schema["additionalProperties"] == false)
    }

    @Test func taskIsPersonaNeutral() {
        let task = Prompts.socialTask(.neutral)
        #expect(!task.contains("Patrick"))
        #expect(task.contains("Mastodon"))
        #expect(task.contains("Bluesky"))
        #expect(task.contains("Instagram"))
    }

    @Test func socialTeasersOverMock() async throws {
        let host = CoreTestSupport.uniqueHost("claude")
        let log = CoreRequestLog()
        CoreMockURLProtocol.register(host: host) { request, body in
            log.append(request, body)
            let payload = #"{"mastodon":"Espresso-Woche!","bluesky":"Espresso.","instagram":"Kaffee-Caption. Link in Bio.","newsletter":"Kaffee. Viel Kaffee.","hashtags":["Kaffee","Espresso"]}"#
            let escaped = payload.replacingOccurrences(of: "\"", with: "\\\"")
            let reply = #"{"content":[{"type":"text","text":"\#(escaped)"}],"stop_reason":"end_turn","usage":{"input_tokens":1,"output_tokens":2}}"#
            return CoreMockURLProtocol.Reply(body: Data(reply.utf8))
        }
        let client = ClaudeClient(apiKey: "sk", session: CoreTestSupport.session(), baseURL: URL(string: "https://\(host)")!)
        let engine = StyleEngine(client: client)
        let teasers = try await engine.socialTeasers(for: "Text", title: "Kaffee", url: url,
                                                     dossier: StyleDossier(markdown: "Stil"))
        #expect(teasers.mastodon.hasPrefix("Espresso-Woche!"))
        #expect(teasers.mastodon.contains("#Kaffee"))
        #expect(teasers.bluesky.contains(url.absoluteString))
        #expect(teasers.newsletter == "Kaffee. Viel Kaffee.")
        let entry = try #require(log.entries.first)
        let json = try CoreTestSupport.json(entry.body)
        #expect(json["model"] as? String == ClaudeModel.sonnet.rawValue)
    }
}
