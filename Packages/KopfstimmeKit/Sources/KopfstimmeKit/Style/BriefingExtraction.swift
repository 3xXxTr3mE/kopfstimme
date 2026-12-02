import Foundation

// MARK: - FollowUpQuestion

/// Rückfrage von Claude zu losen Gedanken; `field` sagt, in welches Briefing-Feld die Antwort gehört.
public struct FollowUpQuestion: Sendable, Codable, Equatable, Identifiable {
    public enum Field: String, Sendable, Codable, CaseIterable {
        case topic, notes, personalMoment
    }

    public var id: UUID
    public var text: String
    public var field: Field

    public init(id: UUID = UUID(), text: String, field: Field) {
        self.id = id
        self.text = text
        self.field = field
    }
}

// MARK: - BriefingExtraction

/// Ergebnis von „Kopf ausleeren“: Briefing-Vorschlag (bereits mit dem vorhandenen Briefing zusammengeführt)
/// plus 0–3 Rückfragen.
public struct BriefingExtraction: Sendable, Codable, Equatable {
    /// Höchstzahl an Rückfragen.
    static let maxQuestions = 3

    public var briefing: Briefing
    /// false, wenn die Gedanken keine erkennbare Stimmung tragen – dann steht in `briefing.mood` die vorhandene.
    public var moodDetected: Bool
    public var questions: [FollowUpQuestion] // 0–3

    public init(briefing: Briefing, moodDetected: Bool, questions: [FollowUpQuestion]) {
        self.briefing = briefing
        self.moodDetected = moodDetected
        self.questions = questions
    }

    // MARK: Nachbearbeitung (intern)

    /// Alle http(s)-URLs, die NSDataDetector im Text findet – in Reihenfolge, ohne Duplikate.
    static func detectedLinks(in text: String) -> [URL] {
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else { return [] }
        var result: [URL] = []
        let range = NSRange(text.startIndex..., in: text)
        for match in detector.matches(in: text, range: range) {
            guard let url = match.url, isWebURL(url),
                  !result.contains(where: { linkKey($0) == linkKey(url) }) else { continue }
            result.append(url)
        }
        return result
    }

    /// Vorhandene Links + vorgeschlagene Links, die wörtlich in den Gedanken stehen + alle dort gefundenen URLs.
    static func mergeLinks(existing: [URL], proposed: [String], thoughts: String) -> [URL] {
        let detected = detectedLinks(in: thoughts)
        let detectedKeys = Set(detected.map(linkKey))
        var result: [URL] = []
        func add(_ url: URL) {
            guard !result.contains(where: { linkKey($0) == linkKey(url) }) else { return }
            result.append(url)
        }
        existing.forEach(add)
        for raw in proposed {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: trimmed), isWebURL(url), detectedKeys.contains(linkKey(url)) else { continue }
            add(url)
        }
        detected.forEach(add)
        return result
    }

    /// Vorhandene Notizen bleiben unverändert; neue Stichpunkte werden angehängt, wenn sie dort noch nicht stehen.
    static func mergeNotes(existing: String, extracted: String) -> String {
        let existingTrimmed = existing.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set(bulletLines(existing).map(TextTools.comparisonKey))
        var additions: [String] = []
        for line in bulletLines(extracted) {
            let key = TextTools.comparisonKey(line)
            guard !key.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            additions.append("- \(line)")
        }
        if existingTrimmed.isEmpty { return additions.joined(separator: "\n") }
        if additions.isEmpty { return existing }
        return existingTrimmed + "\n" + additions.joined(separator: "\n")
    }

    /// Zeilen ohne Aufzählungszeichen, getrimmt, ohne Leere.
    static func bulletLines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).compactMap { raw -> String? in
            var line = raw.trimmingCharacters(in: .whitespaces)
            for prefix in ["- ", "– ", "• ", "* "] where line.hasPrefix(prefix) {
                line = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                break
            }
            return line.isEmpty ? nil : line
        }
    }

    private static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        return !(url.host ?? "").isEmpty
    }

    /// Vergleichsschlüssel: ohne abschließenden Schrägstrich, Host klein.
    private static func linkKey(_ url: URL) -> String {
        var s = url.absoluteString
        if let host = url.host { s = s.replacingOccurrences(of: host, with: host.lowercased()) }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}

// MARK: - StyleEngine: Kopf ausleeren

extension StyleEngine {

    /// Sonnet (effort low), Structured Output, ohne Stil-Dossier: sortiert lose, getippte oder diktierte Gedanken
    /// in ein Briefing und liefert 0–3 Rückfragen. `existing` hat Vorrang (nur ergänzen, nichts überschreiben).
    /// Wirft ohne Netzwerkaufruf `.noThoughts` bei leeren Gedanken,
    /// `.incomplete` bei max_tokens und `.refusal` bei Ablehnung.
    public func extractBriefing(from thoughts: String, existing: Briefing = Briefing(),
                                attachments: [BriefingAttachment] = [],
                                categories: [String] = []) async throws -> BriefingExtraction {
        guard !thoughts.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw KopfstimmeError.noThoughts
        }
        let request = Self.extractionRequest(thoughts: thoughts, existing: existing, attachments: attachments,
                                             categories: categories, author: author)
        let response = try await client.send(request)
        try Self.requireComplete(response, what: "Das Sortieren deiner Gedanken")
        let wire = try ClaudeClient.decodeJSON(response.text, as: BriefingExtractionWire.self,
                                               stopReason: response.stopReason)
        return wire.extraction(thoughts: thoughts, existing: existing, categories: categories)
    }

    static func extractionRequest(thoughts: String, existing: Briefing = Briefing(),
                                  attachments: [BriefingAttachment] = [], categories: [String] = [],
                                  author: AuthorProfile = .neutral) -> MessagesRequest {
        var content: [ContentBlock] = [.text(Prompts.extractionUser(thoughts: thoughts, existing: existing,
                                                                    attachments: attachments,
                                                                    categories: categories, author: author))]
        content += Prompts.attachmentBlocks(attachments)
        return MessagesRequest(
            model: .sonnet,
            maxTokens: MessagesRequest.defaultMaxTokens,
            system: [.text(Prompts.extractionTask(author))],
            messages: [ChatMessage(role: .user, content: content)],
            jsonSchema: StyleSchemas.extraction(categories: categories),
            effort: .low
        )
    }
}
