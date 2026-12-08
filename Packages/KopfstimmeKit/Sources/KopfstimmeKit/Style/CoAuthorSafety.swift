import Foundation

/// Prüfungen für Co-Autor-Vorschläge: Claude darf keine Fotos verlieren und keine fremden Links einschleusen
/// (etwa über Text in importierten Notizen, der Claude zu einem Remote-Bild verleitet).
public enum CoAuthorSafety {

    /// IDs der eigenen Fotos (`kopfstimme-image://<id>`) in Reihenfolge – auch mehrfach vorkommende.
    public static func imageReferences(in markdown: String) -> [String] {
        matches(of: #"kopfstimme-image://([^\s)"]+)"#, in: markdown, group: 1)
    }

    /// Alle http(s)-Adressen im Text (ohne angehängte Satzzeichen).
    public static func urls(in text: String) -> [String] {
        matches(of: #"https?://[^\s)\]>"'<]+"#, in: text, group: 0).map {
            var url = $0
            while let last = url.last, ".,;:!?".contains(last) { url.removeLast() }
            return url
        }
    }

    /// Adressen in `proposed`, die in keiner der Quellen (Originaltext, Notizen, Links, Diktat) vorkommen –
    /// in Reihenfolge, ohne Doppelte. Leer = nichts Fremdes.
    public static func newURLs(in proposed: String, comparedTo sources: [String]) -> [String] {
        let known = sources.joined(separator: "\n")
        var seen = Set<String>()
        return urls(in: proposed).filter { url in
            guard !known.contains(url), !seen.contains(url) else { return false }
            seen.insert(url)
            return true
        }
    }

    /// Fotos gleich (als Multimenge – Verschieben ist erlaubt, Verlieren oder Verdoppeln nicht)?
    public static func keepsImages(original: String, proposed: String) -> Bool {
        imageReferences(in: original).sorted() == imageReferences(in: proposed).sorted()
    }

    private static func matches(of pattern: String, in text: String, group: Int) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            let range = match.range(at: group)
            return range.location == NSNotFound ? nil : ns.substring(with: range)
        }
    }
}
