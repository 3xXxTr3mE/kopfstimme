import Foundation

/// Prüfungen für Co-Autor-Vorschläge: Claude darf keine Fotos verlieren und keine fremden Links einschleusen
/// (etwa über Text in importierten Notizen, der Claude zu einem Remote-Bild verleitet).
public enum CoAuthorSafety {

    /// Was an einem Vorschlag nicht stimmt.
    public enum Violation: Sendable, Equatable {
        /// Ein eigenes Foto fehlt oder steht doppelt drin.
        case imagesChanged
        /// Links, die in keiner Quelle vorkommen.
        case foreignLinks([String])
        /// Deutlich kürzer als der Ausgangstext (Claude hat vermutlich etwas weggelassen).
        case tooShort

        /// Kurze Begründung für Fehlermeldungen.
        public var reason: String {
            switch self {
            case .imagesChanged: "Darin fehlte ein Foto oder es stand doppelt drin."
            case .foreignLinks: "Darin stand ein Link, der nicht von dir stammt."
            case .tooShort: "Sie war deutlich kürzer als dein Text."
            }
        }
    }

    /// IDs der eigenen Fotos (`kopfstimme-image://<id>`) in Reihenfolge – auch mehrfach vorkommende.
    public static func imageReferences(in markdown: String) -> [String] {
        matches(of: #"kopfstimme-image://([^\s)"]+)"#, in: markdown, group: 1)
    }

    /// Alle Adressen im Text (ohne angehängte Satzzeichen), unabhängig von Groß-/Kleinschreibung:
    /// `http(s)://…`, protokollrelative `//host/…`, `www.…` und `mailto:…`. Eigene Fotos
    /// (`kopfstimme-image://`) zählen nicht dazu.
    public static func urls(in text: String) -> [String] {
        let pattern = #"(?:(?<![\w])https?://|(?<![\w:/])//(?=[\w-])|(?<![\w./@-])www\.|(?<![\w])mailto:)[^\s)\]>"'<]+"#
        return matches(of: pattern, in: text, group: 0, options: [.caseInsensitive]).map {
            var url = $0
            while let last = url.last, ".,;:!?".contains(last) { url.removeLast() }
            return url
        }
    }

    /// Vergleichsschlüssel einer Adresse: klein geschrieben, ohne `http(s)://` bzw. `//`, ohne Schrägstrich am Ende.
    /// So gelten `HTTPS://Example.com/a`, `https://example.com/a/` und `www.…`-Formen derselben Adresse als gleich.
    public static func normalizedKey(_ url: String) -> String {
        var key = url.lowercased()
        for prefix in ["https://", "http://", "//"] where key.hasPrefix(prefix) {
            key.removeFirst(prefix.count)
            break
        }
        while key.hasSuffix("/") { key.removeLast() }
        return key
    }

    /// Adressen in `proposed`, die in keiner der Quellen (Originaltext, Notizen, Links, Diktat) vorkommen –
    /// in Reihenfolge, ohne Doppelte. Verglichen wird exakt über `normalizedKey(_:)`, nicht über Teilstrings.
    /// Leer = nichts Fremdes.
    public static func newURLs(in proposed: String, comparedTo sources: [String]) -> [String] {
        let known = Set(sources.flatMap { urls(in: $0) }.map(normalizedKey))
        var seen = Set<String>()
        return urls(in: proposed).filter { url in
            let key = normalizedKey(url)
            guard !known.contains(key), !seen.contains(key) else { return false }
            seen.insert(key)
            return true
        }
    }

    /// Fotos gleich (als Multimenge – Verschieben ist erlaubt, Verlieren oder Verdoppeln nicht)?
    public static func keepsImages(original: String, proposed: String) -> Bool {
        imageReferences(in: original).sorted() == imageReferences(in: proposed).sorted()
    }

    /// Die eine Liste der Quellen, aus denen Links in einem Vorschlag stammen dürfen: der Text selbst und die
    /// Notizen (Thema, Notizen, persönlicher Moment, Links). Alle Co-Autor-Prüfungen nutzen diese Funktion.
    public static func linkSources(for context: CoAuthorContext, extra: [String] = []) -> [String] {
        var sources = [context.markdown]
        if let b = context.briefing {
            sources += [b.topic, b.notes, b.personalMoment] + b.links.map(\.absoluteString)
        }
        return sources + extra
    }

    /// Prüft einen fertigen Gesamttext gegen den Ausgangstext: Fotos gleich, keine fremden Links und – mit
    /// `minimumRatio` – nicht deutlich kürzer (erst ab 80 Zeichen Ausgangstext). `nil` = in Ordnung.
    public static func violation(original: String, proposed: String, sources: [String],
                                 minimumRatio: Double? = nil) -> Violation? {
        guard keepsImages(original: original, proposed: proposed) else { return .imagesChanged }
        let foreign = newURLs(in: proposed, comparedTo: [original] + sources)
        guard foreign.isEmpty else { return .foreignLinks(foreign) }
        if let minimumRatio {
            let length = original.trimmingCharacters(in: .whitespacesAndNewlines).count
            let proposedLength = proposed.trimmingCharacters(in: .whitespacesAndNewlines).count
            if length >= 80, Double(proposedLength) < Double(length) * minimumRatio { return .tooShort }
        }
        return nil
    }

    private static func matches(of pattern: String, in text: String, group: Int,
                                options: NSRegularExpression.Options = []) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            let range = match.range(at: group)
            return range.location == NSNotFound ? nil : ns.substring(with: range)
        }
    }
}
