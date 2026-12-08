import Foundation

extension StyleEngine {
    // MARK: - Antwort auf Kommentare

    /// Haiku: kurzer Antwortvorschlag auf einen Leserkommentar in der Stimme des Dossiers.
    /// Nur ein Vorschlag – gesendet wird erst auf ausdrücklichen Tipp (`WordPressClient.reply`).
    public func replySuggestion(to comment: WPComment, postExcerpt: String = "", parent: WPComment? = nil,
                                dossier: StyleDossier) async throws -> String {
        let request = Self.commentReplyRequest(comment: comment, postExcerpt: postExcerpt, parent: parent,
                                               dossier: dossier, author: author)
        let response = try await client.send(request)
        try Self.requireComplete(response, what: "Der Antwortvorschlag")
        let reply = Self.cleanCommentReply(response.text)
        guard !reply.isEmpty else {
            throw KopfstimmeError.incomplete("Claude hat keinen Antwortvorschlag geliefert. Versuch es nochmal.")
        }
        return reply
    }

    static func commentReplyRequest(comment: WPComment, postExcerpt: String, parent: WPComment?,
                                    dossier: StyleDossier, author: AuthorProfile = .neutral) -> MessagesRequest {
        MessagesRequest(
            model: .haiku,
            maxTokens: 2_000,
            system: Prompts.systemBlocks(dossier: dossier, examples: [], task: Prompts.commentReplyTask(author),
                                         author: author),
            messages: [.user(Prompts.commentReplyUser(comment: comment, postExcerpt: postExcerpt, parent: parent))],
            effort: .low
        )
    }

    /// Entfernt Zäune, versehentliche Tags und Anführungszeichen drumherum.
    static func cleanCommentReply(_ text: String) -> String {
        var s = TextTools.cleanModelMarkdown(text)
        for tag in ["<reply>", "</reply>", "<comment>", "</comment>"] {
            s = s.replacingOccurrences(of: tag, with: "")
        }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count > 1, let first = s.first, let last = s.last,
           (first == "\"" && last == "\"") || (first == "„" && last == "“") {
            s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }
}
