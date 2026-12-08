import Foundation

// MARK: - Schema

extension StyleSchemas {
    /// Teaser je Kanal + Hashtag-Kandidaten. Link und Hashtags setzt das Kit selbst.
    static let socialTeasers: JSONValue = object([
        "mastodon": string,
        "bluesky": string,
        "instagram": string,
        "newsletter": string,
        "hashtags": array(string)
    ])
}

// MARK: - Prompts

extension Prompts {
    static func socialTask(_ a: AuthorProfile) -> String { """
    # Deine Aufgabe: Teaser für Social Media und Newsletter
    \(a.person.Nom) hat den folgenden Beitrag fertig und möchte ihn ankündigen. Schreib je Kanal einen kurzen Teaser \
    in der Stimme von \(a.person.dat) (Dossier, Lernnotizen) – Ich-Form, persönlich, konkret, macht neugierig, \
    ohne das Fazit komplett zu verraten. Alles auf Deutsch.
    - mastodon (Mastodon): 1–3 Sätze, höchstens etwa 380 Zeichen. Ohne Link und ohne Hashtags (die werden angehängt).
    - bluesky (Bluesky): 1–2 Sätze, höchstens etwa 230 Zeichen. Ohne Link und ohne Hashtags.
    - instagram (Instagram): Bildunterschrift mit 2–5 kurzen Sätzen, Zeilenumbrüche erlaubt, endet mit einem Hinweis wie \
    „Link in Bio“ (Links sind auf Instagram nicht klickbar). Ohne URL und ohne Hashtags.
    - newsletter: 2–3 Sätze Einleitung für eine Newsletter-Mail, die auf den Beitrag neugierig macht. Ohne Link.
    - hashtags: 4–10 passende Schlagwörter ohne #, ohne Leerzeichen (CamelCase), die wichtigsten zuerst – \
    Themen, Produkte und Marken aus dem Text in korrekter Schreibweise.
    Keine Emojis, sofern das Dossier sie nicht als Gewohnheit beschreibt. Keine Floskeln wie \
    „Neuer Blogpost!“ oder „Schaut gern vorbei“ als ganzer Inhalt. Erfinde keine Fakten, die nicht im Beitrag stehen.
    Antworte ausschließlich im vorgegebenen JSON-Format.
    """ }

    static func socialUser(markdown: String, title: String) -> String {
        """
        ## Titel
        \(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "(ohne Titel)" : title)

        ## Beitrag
        \(TextTools.truncateWords(markdown, maxWords: 3_000))
        """
    }
}

// MARK: - Engine

extension StyleEngine {
    /// Sonnet (gleiches Dossier-Präfix wie beim Schreiben → Cache-Treffer), Structured Output.
    /// Ohne `url` steht `SocialLimits.linkPlaceholder` im Text (später per `fillingLink` ersetzen).
    public func socialTeasers(for markdown: String, title: String, url: URL?,
                              dossier: StyleDossier) async throws -> SocialTeasers {
        let request = Self.socialTeasersRequest(markdown: markdown, title: title, dossier: dossier, author: author)
        let wire = try await client.sendJSON(request, as: SocialTeasersWire.self)
        return wire.teasers(url: url)
    }

    static func socialTeasersRequest(markdown: String, title: String, dossier: StyleDossier,
                                     author: AuthorProfile = .neutral) -> MessagesRequest {
        MessagesRequest(
            model: .sonnet,
            maxTokens: 8_000,
            system: Prompts.systemBlocks(dossier: dossier, examples: [], task: Prompts.socialTask(author),
                                         author: author),
            messages: [.user(Prompts.socialUser(markdown: markdown, title: title))],
            jsonSchema: StyleSchemas.socialTeasers,
            effort: .low
        )
    }
}
