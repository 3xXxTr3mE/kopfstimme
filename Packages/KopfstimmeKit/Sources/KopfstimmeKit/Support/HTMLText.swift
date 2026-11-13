import Foundation
import Synchronization

/// HTML-Hilfen: Entities dekodieren, Text und Attribute escapen.
public enum HTMLText {
    /// Dekodiert benannte (&amp; &hellip; …) und numerische (&#8211; &#x2013;) Entities.
    public static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = ""
        out.reserveCapacity(text.count)
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character == "&", let semicolon = text[index...].prefix(12).firstIndex(of: ";") {
                let entity = text[text.index(after: index)..<semicolon]
                if let decoded = decodeEntity(entity) {
                    out += decoded
                    index = text.index(after: semicolon)
                    continue
                }
            }
            out.append(character)
            index = text.index(after: index)
        }
        return out
    }

    /// Escaped &, < und > für Text-Inhalte.
    public static func escapeText(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            default: out.append(character)
            }
        }
        return out
    }

    /// Escaped &, <, > und " für Attributwerte.
    public static func escapeAttribute(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(character)
            }
        }
        return out
    }

    static func decodeEntity(_ entity: Substring) -> String? {
        guard !entity.isEmpty else { return nil }
        if entity.hasPrefix("#") {
            let body = entity.dropFirst()
            let value: UInt32?
            if body.hasPrefix("x") || body.hasPrefix("X") {
                value = UInt32(body.dropFirst(), radix: 16)
            } else {
                value = UInt32(body, radix: 10)
            }
            guard let code = value, let scalar = Unicode.Scalar(code) else { return nil }
            return String(Character(scalar))
        }
        return namedEntities[String(entity)]
    }

    static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
        "ndash": "\u{2013}", "mdash": "\u{2014}", "hellip": "\u{2026}", "minus": "\u{2212}",
        "lsquo": "\u{2018}", "rsquo": "\u{2019}", "sbquo": "\u{201A}",
        "ldquo": "\u{201C}", "rdquo": "\u{201D}", "bdquo": "\u{201E}",
        "laquo": "\u{00AB}", "raquo": "\u{00BB}", "lsaquo": "\u{2039}", "rsaquo": "\u{203A}",
        "bull": "\u{2022}", "middot": "\u{00B7}", "deg": "\u{00B0}", "times": "\u{00D7}",
        "euro": "\u{20AC}", "pound": "\u{00A3}", "cent": "\u{00A2}", "yen": "\u{00A5}",
        "copy": "\u{00A9}", "reg": "\u{00AE}", "trade": "\u{2122}", "sect": "\u{00A7}", "para": "\u{00B6}",
        "auml": "ä", "ouml": "ö", "uuml": "ü", "Auml": "Ä", "Ouml": "Ö", "Uuml": "Ü", "szlig": "ß",
        "eacute": "é", "egrave": "è", "ecirc": "ê", "aacute": "á", "agrave": "à", "acirc": "â",
        "oacute": "ó", "ograve": "ò", "uacute": "ú", "iacute": "í", "ccedil": "ç", "ntilde": "ñ",
        "Eacute": "É", "shy": "\u{00AD}", "zwj": "\u{200D}", "zwnj": "\u{200C}",
        "thinsp": "\u{2009}", "ensp": "\u{2002}", "emsp": "\u{2003}",
        "frac12": "½", "frac14": "¼", "frac34": "¾", "hearts": "♥", "rarr": "→", "larr": "←",
    ]
}

/// Interne Regex-Helfer (NSRegularExpression). Kompilierte Ausdrücke werden zwischengespeichert –
/// `plainText` & Co. laufen für jeden Korpus-Post, das Neu-Kompilieren war der Hauptkostenfaktor.
enum RegexText {
    private struct Key: Hashable {
        let pattern: String
        let options: UInt
    }

    private static let cache = Mutex<[Key: NSRegularExpression]>([:])

    static func regex(_ pattern: String, options: NSRegularExpression.Options) -> NSRegularExpression? {
        let key = Key(pattern: pattern, options: options.rawValue)
        if let cached = cache.withLock({ $0[key] }) { return cached }
        guard let compiled = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        cache.withLock { $0[key] = compiled }
        return compiled
    }

    static func replace(_ pattern: String, in text: String, with template: String,
                        options: NSRegularExpression.Options = [.caseInsensitive]) -> String {
        guard let regex = regex(pattern, options: options) else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }

    /// Ersetzt jede Fundstelle durch das Ergebnis von `transform` (Gruppen: [0] = gesamte Fundstelle).
    static func replaceMatches(_ pattern: String, in text: String,
                               options: NSRegularExpression.Options = [.caseInsensitive],
                               _ transform: ([String]) -> String) -> String {
        guard let regex = regex(pattern, options: options) else { return text }
        let ns = text as NSString
        var result = ""
        var last = 0
        for match in regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: last, length: match.range.location - last))
            var groups: [String] = []
            for group in 0..<match.numberOfRanges {
                let range = match.range(at: group)
                groups.append(range.location == NSNotFound ? "" : ns.substring(with: range))
            }
            result += transform(groups)
            last = match.range.location + match.range.length
        }
        result += ns.substring(from: last)
        return result
    }

    /// Erste Gruppe der ersten Fundstelle.
    static func firstGroup(_ pattern: String, in text: String,
                           options: NSRegularExpression.Options = [.caseInsensitive]) -> String? {
        guard let regex = regex(pattern, options: options) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else { return nil }
        let range = match.range(at: 1)
        guard range.location != NSNotFound else { return nil }
        return ns.substring(with: range)
    }

    static func normalizeNewlines(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }
}
