import Foundation

/// Kleine, reine Text-Helfer der Stil-Engine (ohne API, testbar).
enum TextTools {

    /// Wörter = durch Leerraum getrennte Stücke, die mindestens einen Buchstaben oder eine Ziffer enthalten.
    static func words(_ text: String) -> [Substring] {
        text.split(whereSeparator: { $0.isWhitespace })
            .filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }
    }

    static func wordCount(_ text: String) -> Int { words(text).count }

    /// Kürzt auf `maxWords` Wörter (Zeilenumbrüche gehen dabei verloren, wenn gekürzt wird).
    static func truncateWords(_ text: String, maxWords: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = trimmed.split(whereSeparator: { $0.isWhitespace })
        guard all.count > maxWords else { return trimmed }
        return all.prefix(maxWords).joined(separator: " ") + " […]"
    }

    /// Zählt Satzenden (., !, ? – eine Folge davon zählt einmal), gefolgt von Leerraum oder Textende.
    static func sentenceCount(_ text: String) -> Int {
        var count = 0
        var inTerminator = false
        var sawContent = false
        for ch in text {
            if ch == "." || ch == "!" || ch == "?" || ch == "…" {
                inTerminator = true
            } else if ch.isWhitespace {
                if inTerminator && sawContent { count += 1; sawContent = false }
                inTerminator = false
            } else {
                inTerminator = false
                if ch.isLetter || ch.isNumber { sawContent = true }
            }
        }
        if sawContent { count += 1 }   // letzter Satz ohne Satzzeichen bzw. am Textende
        return max(count, 0)
    }

    /// Anzahl Vorkommen (ohne Groß-/Kleinschreibung).
    static func occurrences(of needle: String, in haystack: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        return haystack.lowercased().components(separatedBy: needle.lowercased()).count - 1
    }

    /// WordPress-Slug: klein, Umlaute → ae/oe/ue/ss, nur a–z, 0–9 und Bindestriche, max. `maxLength` Zeichen.
    static func slugify(_ input: String, maxLength: Int = 70) -> String {
        var s = input.precomposedStringWithCanonicalMapping.lowercased()
        let replacements: [(String, String)] = [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss"), ("&", " und ")]
        for (from, to) in replacements { s = s.replacingOccurrences(of: from, with: to) }
        s = s.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "de_DE"))
        var result = ""
        var lastWasDash = true   // verhindert führenden Bindestrich
        for scalar in s.unicodeScalars {
            let isAlnum = (scalar >= "a" && scalar <= "z") || (scalar >= "0" && scalar <= "9")
            if isAlnum {
                result.unicodeScalars.append(scalar)
                lastWasDash = false
            } else if !lastWasDash {
                result.append("-")
                lastWasDash = true
            }
        }
        while result.hasSuffix("-") { result.removeLast() }
        if result.count > maxLength {
            let cut = String(result.prefix(maxLength))
            if let dash = cut.lastIndex(of: "-"), cut.distance(from: cut.startIndex, to: dash) > maxLength / 2 {
                result = String(cut[..<dash])
            } else {
                result = cut
            }
            while result.hasSuffix("-") { result.removeLast() }
        }
        return result
    }

    /// Kürzt auf höchstens `maxLength` Zeichen, möglichst an einer Wortgrenze; hängt ggf. „…“ an (zählt mit).
    static func clamp(_ input: String, maxLength: Int, ellipsis: Bool = false) -> String {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > maxLength else { return text }
        let budget = ellipsis ? maxLength - 1 : maxLength
        let cut = String(text.prefix(budget))
        var result = cut
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > budget / 2 {
            result = String(cut[..<space])
        }
        result = result.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:–-—"))
        return ellipsis ? result + "…" : result
    }

    /// Entfernt umschließende ```-Zäune und optional eine führende H1-Zeile aus Modellantworten.
    static func cleanModelMarkdown(_ text: String, dropLeadingH1: Bool = false) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            var lines = s.components(separatedBy: "\n")
            lines.removeFirst()
            if let last = lines.last, last.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                lines.removeLast()
            }
            s = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if dropLeadingH1, s.hasPrefix("# ") {
            if let newline = s.firstIndex(of: "\n") {
                s = String(s[s.index(after: newline)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                s = ""
            }
        }
        return s
    }

    /// Normalisierter Vergleichsschlüssel (für Duplikat-Erkennung).
    static func comparisonKey(_ text: String) -> String {
        text.lowercased()
            .folding(options: [.diacriticInsensitive], locale: Locale(identifier: "de_DE"))
            .filter { $0.isLetter || $0.isNumber }
    }
}
