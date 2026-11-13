import Foundation

/// Wer schreibt und für welchen Blog – fließt in alle Prompts der Stil-Engine ein.
///
/// Die App füllt das aus WordPress (`users/me` → Name, `/wp-json` → Blog-Name und Untertitel).
/// Leere Felder führen zu neutralen Formulierungen („die Autorin bzw. der Autor“, „den Blog“).
public struct AuthorProfile: Sendable, Codable, Equatable {
    public var authorName: String
    public var blogName: String
    public var blogDescription: String

    public init(authorName: String = "", blogName: String = "", blogDescription: String = "") {
        self.authorName = authorName
        self.blogName = blogName
        self.blogDescription = blogDescription
    }

    /// Ohne Namen und Blog – alles neutral.
    public static let neutral = AuthorProfile()

    // MARK: - Prompt-Helfer (intern)

    var trimmedName: String { authorName.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedBlog: String { blogName.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedDescription: String? {
        let text = blogDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
    var hasName: Bool { !trimmedName.isEmpty }

    /// Vorname (erstes Wort) für kurze Verweise.
    var firstName: String {
        trimmedName.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? trimmedName
    }

    /// Verweise auf die Person in den nötigen Fällen. Mit Namen immer der Vorname.
    struct Person {
        let nom: String
        let dat: String
        let acc: String
        /// Nominativ mit großem Anfangsbuchstaben (Satzanfang).
        var Nom: String { nom.prefix(1).uppercased() + nom.dropFirst() }
    }

    var person: Person {
        if hasName {
            return Person(nom: firstName, dat: firstName, acc: firstName)
        }
        return Person(nom: "die Autorin bzw. der Autor",
                      dat: "der Autorin bzw. dem Autor",
                      acc: "die Autorin bzw. den Autor")
    }

    /// „den Blog „X““ bzw. „den Blog“ (Akkusativ, z. B. nach „schreibt“).
    var blogPhrase: String {
        trimmedBlog.isEmpty ? "einen deutschsprachigen Blog" : "den Blog „\(trimmedBlog)“"
    }

    /// Akkusativ nach „für“.
    var blogPhraseAccusative: String {
        trimmedBlog.isEmpty ? "den Blog" : "den Blog „\(trimmedBlog)“"
    }

    /// Genitiv („des Blogs „X““).
    var blogPhraseGenitive: String {
        trimmedBlog.isEmpty ? "eines deutschsprachigen Blogs" : "des Blogs „\(trimmedBlog)“"
    }

    /// Dativ nach „aus“.
    var blogPhraseDative: String {
        trimmedBlog.isEmpty ? "dem eigenen Blog" : "dem Blog „\(trimmedBlog)“"
    }
}
