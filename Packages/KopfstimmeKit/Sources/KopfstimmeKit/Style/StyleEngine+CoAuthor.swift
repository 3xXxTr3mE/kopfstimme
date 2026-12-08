import Foundation

/// Claude als Co-Autor. Alle Aktionen liefern einen Vorschlag (kompletten neuen Text bzw. neue Absätze), den die App
/// über `SuggestionReview` anzeigt – das Kit ändert nie selbst etwas am gespeicherten Text.
extension StyleEngine {

    /// Mindestanteil der Originallänge, den eine Antwort haben muss, bevor sie als Vorschlag gilt.
    static let reworkMinimumRatio = 0.4
    static let integrateMinimumRatio = 0.8

    // MARK: - Ordnen

    /// Sonnet: Reihenfolge, Absätze, Zwischenüberschriften; Formulierungen bleiben. Ergebnis = kompletter neuer Text.
    public func organize(_ ctx: CoAuthorContext, dossier: StyleDossier?) async throws -> String {
        let response = try await client.send(Self.organizeRequest(ctx, dossier: dossier, author: author))
        try Self.requireComplete(response, what: "Das Ordnen")
        return try Self.applyingResult(response.text, to: ctx.markdown, focus: ctx.focus,
                                       passageOffset: ctx.passageOffset, minimumRatio: Self.reworkMinimumRatio,
                                       allowedSources: Self.allowedSources(ctx))
    }

    static func organizeRequest(_ ctx: CoAuthorContext, dossier: StyleDossier?,
                                author: AuthorProfile = .neutral) -> MessagesRequest {
        reworkRequest(ctx, dossier: dossier, task: Prompts.organizeTask(author), author: author)
    }

    // MARK: - Polieren

    /// Sonnet: Sprache glätten, Inhalt und Stimme bleiben. Ergebnis = kompletter neuer Text.
    public func polish(_ ctx: CoAuthorContext, dossier: StyleDossier?) async throws -> String {
        let response = try await client.send(Self.polishRequest(ctx, dossier: dossier, author: author))
        try Self.requireComplete(response, what: "Das Polieren")
        return try Self.applyingResult(response.text, to: ctx.markdown, focus: ctx.focus,
                                       passageOffset: ctx.passageOffset, minimumRatio: Self.reworkMinimumRatio,
                                       allowedSources: Self.allowedSources(ctx))
    }

    static func polishRequest(_ ctx: CoAuthorContext, dossier: StyleDossier?,
                              author: AuthorProfile = .neutral) -> MessagesRequest {
        reworkRequest(ctx, dossier: dossier, task: Prompts.polishTask(author), author: author)
    }

    private static func reworkRequest(_ ctx: CoAuthorContext, dossier: StyleDossier?, task: String,
                                      author: AuthorProfile) -> MessagesRequest {
        let body = splitTitle(ctx.markdown).body
        var passage: String?
        if case .passage(let p) = ctx.focus, !p.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { passage = p }
        let words = TextTools.wordCount(passage ?? body)
        return MessagesRequest(
            model: .sonnet,
            maxTokens: min(max(MessagesRequest.defaultMaxTokens, words * 6 + 12_000), 48_000),
            system: coAuthorSystem(dossier: dossier, examples: [], task: task, author: author),
            messages: [.user(Prompts.rework(body: body, passage: passage, briefing: ctx.briefing, title: ctx.title,
                                            author: author))],
            effort: .medium
        )
    }

    // MARK: - Weiter

    /// Sonnet, gestreamt: NUR die neuen Absätze für die Schreibmarke (`.cursor`, sonst Textende).
    /// Einfügen mit `StyleEngine.inserting(_:into:at:)`.
    public func continueWriting(_ ctx: CoAuthorContext, dossier: StyleDossier?,
                                examples: [WPPost]) -> AsyncThrowingStream<StreamEvent, Error> {
        client.stream(Self.continueRequest(ctx, dossier: dossier, examples: examples.map(Self.example), author: author))
    }

    static func continueRequest(_ ctx: CoAuthorContext, dossier: StyleDossier?, examples: [ExampleText],
                                author: AuthorProfile = .neutral) -> MessagesRequest {
        let markdown = ctx.markdown
        let split = splitTitle(markdown)
        let index = insertionIndex(in: markdown, at: ctx.focus, passageOffset: ctx.passageOffset)
        let bodyStart = markdown.index(markdown.startIndex, offsetBy: split.prefix.count)
        let before = index > bodyStart ? String(markdown[bodyStart..<index]) : ""
        let after = index > bodyStart ? String(markdown[index...]) : split.body
        return MessagesRequest(
            model: .sonnet,
            maxTokens: 16_000,
            system: coAuthorSystem(dossier: dossier, examples: examples, task: Prompts.continueTask(author),
                                   author: author),
            messages: [.user(Prompts.continueUser(before: before, after: after, briefing: ctx.briefing,
                                                  title: ctx.title, author: author))],
            effort: .medium
        )
    }

    /// Fügt neue Absätze an der Fokus-Stelle ein: bei Schreibmarke/Markierung am Ende des betroffenen Absatzes,
    /// sonst am Textende; mit sauberer Absatztrennung.
    /// Vor dem Anzeigen mit `CoAuthorSafety.newURLs(in:comparedTo:)` prüfen: Weiter-Text darf keine fremden Links
    /// mitbringen.
    public static func inserting(_ addition: String, into markdown: String, at focus: CoAuthorFocus,
                                 passageOffset: Int? = nil) -> String {
        let add = cleanCoAuthor(addition, original: markdown)
        guard !add.isEmpty else { return markdown }
        guard !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return add }
        let index = insertionIndex(in: markdown, at: focus, passageOffset: passageOffset)
        let before = String(markdown[..<index]).replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression)
        let after = String(markdown[index...]).replacingOccurrences(of: #"^\s+"#, with: "", options: .regularExpression)
        var result = before + (before.isEmpty ? "" : "\n\n") + add
        if after.isEmpty {
            if markdown.hasSuffix("\n") { result += "\n" }
        } else {
            result += "\n\n" + after
        }
        return result
    }

    /// Einfügestelle: Ende des Absatzes, in dem Schreibmarke bzw. Markierung liegt; sonst Textende.
    static func insertionIndex(in markdown: String, at focus: CoAuthorFocus,
                               passageOffset: Int? = nil) -> String.Index {
        let start: String.Index
        switch focus {
        case .whole:
            return markdown.endIndex
        case .cursor(let offset):
            start = characterIndex(utf16Offset: offset, in: markdown)
        case .passage(let passage):
            guard !passage.isEmpty else { return markdown.endIndex }
            // Mehrdeutig ohne Position: wie bisher die erste Stelle (Weiter wirft nicht, es fügt nur ein).
            let range = (try? locate(passage, in: markdown, offset: passageOffset))
                ?? markdown.range(of: passage)
            guard let range else { return markdown.endIndex }
            start = range.upperBound
        }
        if let breakRange = markdown.range(of: #"\n[ \t]*\n"#, options: .regularExpression, range: start..<markdown.endIndex) {
            return breakRange.lowerBound
        }
        return markdown.endIndex
    }

    // MARK: - Nachfragen

    /// Sonnet, Structured Output: 2–4 Fragen mit wörtlichem Anker im Text.
    public func askQuestions(_ ctx: CoAuthorContext, dossier: StyleDossier?) async throws -> [TextQuestion] {
        let wire = try await client.sendJSON(Self.questionsRequest(ctx, dossier: dossier, author: author),
                                             as: TextQuestionsWire.self)
        return wire.textQuestions()
    }

    static func questionsRequest(_ ctx: CoAuthorContext, dossier: StyleDossier?,
                                 author: AuthorProfile = .neutral) -> MessagesRequest {
        var passage: String?
        if case .passage(let p) = ctx.focus, !p.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { passage = p }
        return MessagesRequest(
            model: .sonnet,
            maxTokens: 8_000,
            system: coAuthorSystem(dossier: dossier, examples: [], task: Prompts.questionsTask(author), author: author),
            messages: [.user(Prompts.questionsUser(body: splitTitle(ctx.markdown).body, passage: passage,
                                                   briefing: ctx.briefing, title: ctx.title, author: author))],
            jsonSchema: StyleSchemas.textQuestions,
            effort: .medium
        )
    }

    // MARK: - Gesprochenes einbauen

    /// Sonnet: baut Diktat bzw. Antwort auf eine Rückfrage in den Text ein. Ergebnis = kompletter neuer Text,
    /// der übrige Text bleibt wörtlich. Leeres Diktat → `.noThoughts` (ohne Anfrage).
    public func integrate(_ spoken: String, into ctx: CoAuthorContext, dossier: StyleDossier?,
                          question: TextQuestion? = nil) async throws -> String {
        guard !spoken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw KopfstimmeError.noThoughts }
        let request = Self.integrateRequest(spoken, into: ctx, dossier: dossier, question: question, author: author)
        let response = try await client.send(request)
        try Self.requireComplete(response, what: "Das Einbauen")
        return try Self.applyingResult(response.text, to: ctx.markdown, focus: .whole,
                                       minimumRatio: Self.integrateMinimumRatio,
                                       allowedSources: Self.allowedSources(ctx) + [spoken])
    }

    static func integrateRequest(_ spoken: String, into ctx: CoAuthorContext, dossier: StyleDossier?,
                                 question: TextQuestion? = nil, author: AuthorProfile = .neutral) -> MessagesRequest {
        let markdown = ctx.markdown
        let split = splitTitle(markdown)
        let bodyStart = markdown.index(markdown.startIndex, offsetBy: split.prefix.count)
        var markerIndex: String.Index?
        var anchor: String?
        if let question, let range = question.anchorRange(in: markdown), range.lowerBound >= bodyStart {
            markerIndex = range.upperBound
            anchor = String(markdown[range])
        } else {
            switch ctx.focus {
            case .cursor(let offset):
                markerIndex = characterIndex(utf16Offset: offset, in: markdown)
            case .passage(let p):
                markerIndex = p.isEmpty ? nil
                    : ((try? locate(p, in: markdown, offset: ctx.passageOffset)) ?? markdown.range(of: p))?.upperBound
            case .whole:
                break
            }
        }
        // Die Marke darf nur einmal vorkommen – steht sie schon im Text des Nutzers, fliegt sie dort raus.
        func unmarked(_ text: some StringProtocol) -> String {
            String(text).replacingOccurrences(of: Prompts.insertionMarker, with: "")
        }
        var body = unmarked(split.body)
        if let index = markerIndex, index >= bodyStart {
            body = unmarked(markdown[bodyStart..<index]) + Prompts.insertionMarker + unmarked(markdown[index...])
        }
        let spoken = unmarked(spoken)
        let words = TextTools.wordCount(split.body) + TextTools.wordCount(spoken)
        return MessagesRequest(
            model: .sonnet,
            maxTokens: min(max(MessagesRequest.defaultMaxTokens, words * 6 + 12_000), 48_000),
            system: coAuthorSystem(dossier: dossier, examples: [], task: Prompts.integrateTask(author), author: author),
            messages: [.user(Prompts.integrateUser(spoken: spoken, bodyWithMarker: body, anchor: anchor,
                                                   question: question?.question, briefing: ctx.briefing,
                                                   title: ctx.title, author: author))],
            effort: .medium
        )
    }

    // MARK: - Bausteine

    /// Mit Dossier dieselben Cache-Blöcke wie alle anderen Aufgaben; ohne Dossier nur „Für wen“ + Aufgabe.
    static func coAuthorSystem(dossier: StyleDossier?, examples: [ExampleText], task: String,
                               author: AuthorProfile) -> [ContentBlock] {
        if let dossier {
            return Prompts.systemBlocks(dossier: dossier, examples: examples, task: task, author: author)
        }
        return [.text(Prompts.about(author)), .text(task)]
    }

    /// Trennt eine führende `# Titel`-Zeile (samt folgendem Leerraum) vom Rest.
    static func splitTitle(_ markdown: String) -> (prefix: String, body: String) {
        guard markdown.hasPrefix("# ") else { return ("", markdown) }
        // `\r\n` ist in Swift *ein* Zeichen – deshalb nach jedem Zeilenumbruch suchen, nicht nur nach `\n`.
        guard let newline = markdown.firstIndex(where: \.isNewline) else { return (markdown, "") }
        let bodyStart = markdown[newline...].firstIndex(where: { !$0.isWhitespace }) ?? markdown.endIndex
        return (String(markdown[..<bodyStart]), String(markdown[bodyStart...]))
    }

    /// Entfernt Codeblock-Zäune, umschließende Tags, die Einfügemarke und einleitende Erklärsätze.
    /// `original`: Text des Autors – steht die vermeintliche Einleitung wörtlich darin, ist sie seine und bleibt.
    static func cleanCoAuthor(_ text: String, original: String? = nil) -> String {
        var s = TextTools.cleanModelMarkdown(text.replacingOccurrences(of: "\r\n", with: "\n"))
        if let regex = try? NSRegularExpression(
            pattern: #"^(Hier|Gerne|Gern|Klar|Okay|Ok|Natürlich|Sicher|Das ist|Dies ist|Folgend)\b[^\n]*:[ \t]*\n"#,
            options: [.caseInsensitive]),
           let match = regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
           let range = Range(match.range, in: s) {
            let line = s[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if original?.contains(line) != true {
                s.removeSubrange(range)
                s = TextTools.cleanModelMarkdown(s)
            }
        }
        var changed = true
        while changed {
            changed = false
            for tag in ["text", "passage", "neu", "diktat"] {
                let open = "<\(tag)>", close = "</\(tag)>"
                if s.hasPrefix(open) {
                    s = String(s.dropFirst(open.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    changed = true
                }
                if s.hasSuffix(close) {
                    s = String(s.dropLast(close.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    changed = true
                }
            }
        }
        s = s.replacingOccurrences(of: Prompts.insertionMarker, with: "")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Setzt Claudes Antwort in den Text ein und prüft sie auf Plausibilität. Die Titelzeile bleibt; bei
    /// `.passage` wird nur die Stelle ersetzt, sonst der ganze Text (ohne Titel).
    /// Prüft zusätzlich: keine Fotos verloren/verdoppelt, keine Links, die nicht aus Text oder `allowedSources`
    /// (Notizen, Links, Diktat) stammen.
    static func applyingResult(_ raw: String, to markdown: String, focus: CoAuthorFocus, passageOffset: Int? = nil,
                               minimumRatio: Double, allowedSources: [String] = []) throws -> String {
        let split = splitTitle(markdown)
        var cleaned = cleanCoAuthor(raw, original: markdown)
        guard !cleaned.isEmpty else { throw KopfstimmeError.implausibleResult("Die Antwort war leer.") }

        func checkLength(of source: String) throws {
            let length = source.trimmingCharacters(in: .whitespacesAndNewlines).count
            guard length >= 80 else { return }
            if Double(cleaned.count) < Double(length) * minimumRatio {
                throw KopfstimmeError.implausibleResult("Sie war deutlich kürzer als dein Text.")
            }
        }

        func checkSafety(of source: String) throws {
            guard CoAuthorSafety.keepsImages(original: source, proposed: cleaned) else {
                throw KopfstimmeError.implausibleResult("Darin fehlte ein Foto oder es stand doppelt drin.")
            }
            guard CoAuthorSafety.newURLs(in: cleaned, comparedTo: [markdown] + allowedSources).isEmpty else {
                throw KopfstimmeError.implausibleResult("Darin stand ein Link, der nicht von dir stammt.")
            }
        }

        if case .passage(let passage) = focus, !passage.isEmpty {
            let bodyStart = markdown.index(markdown.startIndex, offsetBy: split.prefix.count)
            let range = try locate(passage, in: markdown, offset: passageOffset, from: bodyStart)
            if !passage.hasPrefix("# ") { cleaned = TextTools.cleanModelMarkdown(cleaned, dropLeadingH1: true) }
            guard !cleaned.isEmpty else { throw KopfstimmeError.implausibleResult("Die Antwort war leer.") }
            try checkLength(of: passage)
            try checkSafety(of: passage)
            var result = markdown
            result.replaceSubrange(range, with: cleaned)
            return result
        }

        if !split.body.hasPrefix("# ") { cleaned = TextTools.cleanModelMarkdown(cleaned, dropLeadingH1: true) }
        guard !cleaned.isEmpty else { throw KopfstimmeError.implausibleResult("Die Antwort war leer.") }
        try checkLength(of: split.body)
        try checkSafety(of: split.body)
        let trailing = split.body.hasSuffix("\n") ? "\n" : ""
        return split.prefix + cleaned + trailing
    }
}

extension StyleEngine {
    /// Quellen, aus denen Links in einem Vorschlag stammen dürfen: Notizen, persönlicher Moment, Thema, Links.
    static func allowedSources(_ ctx: CoAuthorContext) -> [String] {
        guard let b = ctx.briefing else { return [] }
        return [b.topic, b.notes, b.personalMoment] + b.links.map(\.absoluteString)
    }

    /// Zeichenposition zu einem UTF-16-Offset; liegt er mitten in einem Zeichen (Emoji, Ersatzpaar), wird auf dessen
    /// Anfang abgerundet statt still ans Textende zu springen.
    static func characterIndex(utf16Offset offset: Int, in text: String) -> String.Index {
        let utf16 = text.utf16
        var index = utf16.index(utf16.startIndex, offsetBy: min(max(offset, 0), utf16.count))
        // Erst auf einen Unicode-Skalar, dann auf den Anfang des Zeichens (Graphem) abrunden.
        while index > text.startIndex, index.samePosition(in: text.unicodeScalars) == nil {
            index = utf16.index(before: index)
        }
        if index < text.endIndex {
            let containing = text.rangeOfComposedCharacterSequence(at: index)
            if containing.lowerBound < index { index = containing.lowerBound }
        }
        return index
    }

    /// Findet die markierte Stelle: an `offset`, wenn sie dort steht; sonst die einzige Fundstelle ab `from`.
    /// Mehrfach ohne passenden Offset → `.ambiguousPassage`, gar nicht → `.passageNotFound`.
    static func locate(_ passage: String, in markdown: String, offset: Int?,
                       from start: String.Index? = nil) throws -> Range<String.Index> {
        let lower = start ?? markdown.startIndex
        if let offset {
            let index = characterIndex(utf16Offset: offset, in: markdown)
            if index >= lower, markdown[index...].hasPrefix(passage) {
                return index..<markdown.index(index, offsetBy: passage.count)
            }
        }
        var found: Range<String.Index>?
        var searchStart = lower
        while searchStart < markdown.endIndex,
              let range = markdown.range(of: passage, range: searchStart..<markdown.endIndex) {
            if found != nil { throw KopfstimmeError.ambiguousPassage }
            found = range
            searchStart = markdown.index(after: range.lowerBound)
        }
        guard let found else { throw KopfstimmeError.passageNotFound }
        return found
    }
}

// MARK: - Wire

struct TextQuestionsWire: Decodable, Sendable {
    struct Item: Decodable, Sendable {
        var question: String
        var anchor: String
        var hint: String
    }
    var questions: [Item]

    /// Leere Fragen raus, höchstens vier.
    func textQuestions() -> [TextQuestion] {
        questions.compactMap { item -> TextQuestion? in
            let q = item.question.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { return nil }
            let hint = item.hint.trimmingCharacters(in: .whitespacesAndNewlines)
            return TextQuestion(question: q, anchor: item.anchor.trimmingCharacters(in: .whitespacesAndNewlines),
                                hint: hint.isEmpty ? nil : hint)
        }
        .prefix(4)
        .map { $0 }
    }
}

extension StyleSchemas {
    static let textQuestions: JSONValue = object([
        "questions": array(object([
            "question": string,
            "anchor": string,
            "hint": string
        ]))
    ])
}
