import Foundation

/// Lesbarkeits-Analyse eines Markdown-Textes (nur Foundation, ohne Seiteneffekte, deutsch ausgelegt).
///
/// Kennzahlen: Wörter, Sätze, Absätze, Lesezeit, Amstad-Flesch-Index (deutsche Anpassung:
/// `180 − ASL − 58,5 · ASW`) und Befunde: lange Sätze, Füllwörter, nahe Wortwiederholungen, Passiv (grob).
public struct TextAnalysis: Sendable, Hashable {

    /// Einstufung nach Amstad (0 = sehr schwer, 100 = sehr leicht).
    public enum Level: Int, Sendable, Hashable, CaseIterable, Comparable {
        case veryHard, hard, fairlyHard, standard, fairlyEasy, easy, veryEasy

        public init(score: Double) {
            switch score {
            case 90...: self = .veryEasy
            case 80..<90: self = .easy
            case 70..<80: self = .fairlyEasy
            case 60..<70: self = .standard
            case 50..<60: self = .fairlyHard
            case 30..<50: self = .hard
            default: self = .veryHard
            }
        }

        /// Deutsch, klein, zum Einsetzen in Sätze („Dein Text ist …“).
        public var label: String {
            switch self {
            case .veryEasy: "sehr leicht"
            case .easy: "leicht"
            case .fairlyEasy: "eher leicht"
            case .standard: "mittel"
            case .fairlyHard: "eher schwer"
            case .hard: "schwer"
            case .veryHard: "sehr schwer"
            }
        }

        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Ein Satz über der Grenze `longSentenceLimit`.
    public struct LongSentence: Sendable, Hashable, Identifiable {
        /// Position unter allen Sätzen (0-basiert).
        public var index: Int
        public var text: String
        public var wordCount: Int
        public var id: Int { index }

        public init(index: Int, text: String, wordCount: Int) {
            self.index = index
            self.text = text
            self.wordCount = wordCount
        }
    }

    /// Ein Wort mit Häufigkeit (klein geschrieben).
    public struct WordFrequency: Sendable, Hashable, Identifiable {
        public var word: String
        public var count: Int
        public var id: String { word }

        public init(word: String, count: Int) {
            self.word = word
            self.count = count
        }
    }

    public static let longSentenceLimit = 25
    /// Fenster (in Wörtern), in dem drei gleiche Inhaltswörter als Wiederholung gelten.
    public static let repetitionWindow = 100
    public static let repetitionMinimum = 3

    public var wordCount: Int
    public var sentenceCount: Int
    public var paragraphCount: Int
    public var syllableCount: Int
    public var readingMinutes: Int
    /// Amstad-Flesch-Index 0…100, `nil` bei leerem Text.
    public var fleschScore: Double?
    public var averageSentenceLength: Double
    public var longSentences: [LongSentence]
    /// Häufigste zuerst.
    public var fillerWords: [WordFrequency]
    /// Häufigste zuerst.
    public var repetitions: [WordFrequency]
    public var passiveSentences: [String]

    public var level: Level? { fleschScore.map(Level.init(score:)) }
    public var isEmpty: Bool { wordCount == 0 }
    public var fillerCount: Int { fillerWords.reduce(0) { $0 + $1.count } }

    public static let empty = TextAnalysis(wordCount: 0, sentenceCount: 0, paragraphCount: 0, syllableCount: 0,
                                           readingMinutes: 0, fleschScore: nil, averageSentenceLength: 0,
                                           longSentences: [], fillerWords: [], repetitions: [], passiveSentences: [])

    // MARK: Analyse

    public static func analyze(markdown: String) -> TextAnalysis {
        let paragraphs = blocks(fromMarkdown: markdown)
        guard !paragraphs.isEmpty else { return .empty }

        var sentences: [String] = []
        for paragraph in paragraphs {
            // Läuft im Task eines Aufrufers: Abgebrochen (z. B. weitergetippt) lohnt kein Weiterrechnen –
            // das Ergebnis wird dann ohnehin verworfen.
            if Task.isCancelled { return .empty }
            for unit in paragraph { sentences += self.sentences(in: unit) }
        }
        let sentenceWords = sentences.map(words(in:))
        let allWords = sentenceWords.flatMap { $0 }
        guard !allWords.isEmpty else { return .empty }

        // Eigener Name: Ein lokales `syllables` überdeckte die Funktion `syllables(in:)` – ältere Compiler
        // (CI: Xcode 26) brechen daran ab.
        let syllableCount = allWords.reduce(0) { $0 + syllables(in: $1) }
        let countedSentences = sentenceWords.filter { !$0.isEmpty }.count
        let asl = Double(allWords.count) / Double(max(countedSentences, 1))
        let asw = Double(syllableCount) / Double(allWords.count)
        let score = min(100, max(0, 180 - asl - 58.5 * asw))

        var long: [LongSentence] = []
        var passive: [String] = []
        for (index, sentence) in sentences.enumerated() {
            let count = sentenceWords[index].count
            if count > longSentenceLimit { long.append(.init(index: index, text: sentence, wordCount: count)) }
            if isPassive(sentenceWords[index]) { passive.append(sentence) }
        }

        let lowered = allWords.map { $0.lowercased() }
        return TextAnalysis(
            wordCount: allWords.count,
            sentenceCount: countedSentences,
            paragraphCount: paragraphs.count,
            syllableCount: syllableCount,
            readingMinutes: PublishCheck.readingMinutes(words: allWords.count),
            fleschScore: (score * 10).rounded() / 10,
            averageSentenceLength: asl,
            longSentences: long,
            fillerWords: fillers(in: lowered),
            repetitions: repetitions(in: lowered),
            passiveSentences: passive
        )
    }

    // MARK: Klartext

    /// Lesbarer Klartext: Absätze durch Leerzeilen getrennt, Listenpunkte je Zeile.
    public static func plainText(fromMarkdown markdown: String) -> String {
        blocks(fromMarkdown: markdown).map { $0.joined(separator: "\n") }.joined(separator: "\n\n")
    }

    /// Absätze → Einheiten (eine Einheit = Fließtext-Absatz oder ein Listenpunkt).
    static func blocks(fromMarkdown markdown: String) -> [[String]] {
        var result: [[String]] = []
        var current: [String] = []
        var paragraphLines: [String] = []
        var inFence = false

        func flushParagraph() {
            let text = paragraphLines.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { current.append(text) }
            paragraphLines = []
        }
        func flushBlock() {
            flushParagraph()
            if !current.isEmpty { result.append(current) }
            current = []
        }

        for rawLine in markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                inFence.toggle()
                flushBlock()
                continue
            }
            if inFence { continue }
            if line.isEmpty { flushBlock(); continue }
            if line.hasPrefix("#") { flushBlock(); continue }                     // Überschrift
            if line.allSatisfy({ "-*_ ".contains($0) }) && line.count >= 3 { flushBlock(); continue } // Trennlinie
            while line.hasPrefix(">") { line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces) }
            if let item = listItemText(line) {
                flushParagraph()
                let cleaned = cleanInline(item)
                if !cleaned.isEmpty { current.append(cleaned) }
                continue
            }
            let cleaned = cleanInline(line)
            if !cleaned.isEmpty { paragraphLines.append(cleaned) }
        }
        flushBlock()
        return result
    }

    private static func listItemText(_ line: String) -> String? {
        if let match = line.firstMatch(of: #/^(?:[-*+]|\d{1,3}[.)])\s+(.*)$/#) {
            return String(match.output.1)
        }
        return nil
    }

    private static func cleanInline(_ line: String) -> String {
        var s = line
        s = s.replacing(#/!\[[^\]]*\]\([^)]*\)/#, with: "")                       // Bilder
        s = s.replacing(#/\[([^\]]*)\]\([^)]*\)/#) { String($0.output.1) }       // Links → Text
        s = s.replacing(#/<https?://[^>]*>/#, with: "")                           // Autolinks
        s = s.replacing(#/(?i)\bhttps?://\S+/#, with: "")                          // nackte URLs
        s = s.replacing(#/<[^>]+>/#, with: "")                                    // HTML-Tags
        s = s.replacing(#/[*_`~]+/#, with: "")                                    // Hervorhebungen, Code
        s = s.replacing(#/\s{2,}/#, with: " ")
        return s.trimmingCharacters(in: .whitespaces)
    }

    // MARK: Sätze und Wörter

    private static let abbreviations: Set<String> = [
        "z", "b", "bzw", "usw", "ca", "etc", "nr", "dr", "prof", "vgl", "evtl", "ggf", "inkl", "max", "min",
        "bspw", "sog", "st", "str", "mio", "mrd", "jh", "zb", "dh", "ua", "uvm", "uu", "va", "oä"
    ]

    /// Mehrteilige Abkürzungen aus Einzelbuchstaben („z. B.“) – ein einzelner Buchstabe allein („Vitamin C.“)
    /// beendet dagegen den Satz.
    private static let letterAbbreviations: Set<String> = [
        "z b", "d h", "u a", "s o", "s u", "u u", "v a", "o ä", "u ä", "i d", "d r", "i a", "m e", "o g", "s a"
    ]

    private static let months: Set<String> = [
        "januar", "jänner", "februar", "märz", "april", "mai", "juni", "juli", "august", "september", "oktober",
        "november", "dezember", "jan", "feb", "mär", "apr", "jun", "jul", "aug", "sep", "sept", "okt", "nov", "dez"
    ]

    /// Sätze eines Absatzes; Abkürzungen („z. B.“) und Ordnungszahlen („3. Dezember“) trennen nicht.
    public static func sentences(in text: String) -> [String] {
        let chars = Array(text)
        var result: [String] = []
        var start = 0
        var index = 0
        while index < chars.count {
            let ch = chars[index]
            if ch == "." || ch == "!" || ch == "?" || ch == "…" {
                var end = index
                while end + 1 < chars.count, ".!?…\"“”»«)'’".contains(chars[end + 1]) { end += 1 }
                let atEnd = end + 1 >= chars.count
                let followedBySpace = !atEnd && chars[end + 1].isWhitespace
                if atEnd || followedBySpace {
                    if ch == "." && end == index && isAbbreviationOrNumber(chars, periodAt: index) {
                        index += 1
                        continue
                    }
                    let sentence = String(chars[start...end]).trimmingCharacters(in: .whitespaces)
                    if !sentence.isEmpty { result.append(sentence) }
                    start = end + 1
                    index = end + 1
                    continue
                }
            }
            index += 1
        }
        if start < chars.count {
            let rest = String(chars[start...]).trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty { result.append(rest) }
        }
        return result
    }

    private static func isAbbreviationOrNumber(_ chars: [Character], periodAt index: Int) -> Bool {
        var begin = index
        while begin > 0, !chars[begin - 1].isWhitespace { begin -= 1 }
        let token = String(chars[begin..<index])
        guard !token.isEmpty else { return false }
        let next = word(in: chars, from: index + 1)
        // Ordnungszahl („3. Dezember“, „am 24. dachte“) – eine Jahreszahl oder Großschreibung danach beendet den Satz.
        if token.allSatisfy(\.isNumber) {
            guard token.count <= 2, let next, let first = next.first else { return false }
            return first.isLowercase || months.contains(next.lowercased())
        }
        if token.count == 1, let letter = token.first, letter.isLetter {
            let key = letter.lowercased()
            if let next, next.count == 1, letterAbbreviations.contains(key + " " + next.lowercased()) { return true }
            if let previous = letterBefore(chars, tokenStart: begin),
               letterAbbreviations.contains(previous + " " + key) { return true }
            return false
        }
        let key = token.lowercased().replacingOccurrences(of: ".", with: "")
        return abbreviations.contains(key)
    }

    /// Nächstes Wort ab `start` (ohne Satzzeichen am Ende), `nil` am Textende.
    private static func word(in chars: [Character], from start: Int) -> String? {
        var i = start
        while i < chars.count, chars[i].isWhitespace { i += 1 }
        var word = ""
        while i < chars.count, chars[i].isLetter || chars[i].isNumber { word.append(chars[i]); i += 1 }
        return word.isEmpty ? nil : word
    }

    /// Ein Einzelbuchstabe mit Punkt direkt vor dem Token („z.“ vor „B.“), klein geschrieben.
    private static func letterBefore(_ chars: [Character], tokenStart: Int) -> String? {
        var i = tokenStart - 1
        while i >= 0, chars[i].isWhitespace { i -= 1 }
        guard i >= 1, chars[i] == ".", chars[i - 1].isLetter else { return nil }
        if i >= 2, !chars[i - 2].isWhitespace { return nil }
        return chars[i - 1].lowercased()
    }

    /// Einmal gebaut statt je Wort (heißer Pfad: läuft bei jeder Tipp-Pause über den ganzen Text).
    private static let wordTrimSet = CharacterSet.letters.union(.decimalDigits)
        .union(CharacterSet(charactersIn: "-")).inverted

    /// Wörter = Buchstaben-/Ziffernfolgen (Bindestrich-Wörter zählen als eins).
    static func words(in sentence: String) -> [String] {
        sentence.split(whereSeparator: { $0.isWhitespace || $0 == "/" })
            .map { $0.trimmingCharacters(in: wordTrimSet) }
            .filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }
    }

    // MARK: Silben

    private static let vowels: Set<Character> = ["a", "e", "i", "o", "u", "y", "ä", "ö", "ü"]

    /// Silben eines Wortes über Vokalgruppen (Diphthonge ei/ai/au/eu/äu/ie zählen einfach). Mindestens 1.
    public static func syllables(in word: String) -> Int {
        var count = 0
        var previousWasVowel = false
        for ch in word.lowercased() {
            let isVowel = vowels.contains(ch)
            if isVowel && !previousWasVowel { count += 1 }
            previousWasVowel = isVowel
        }
        return max(count, 1)
    }

    // MARK: Befunde

    static let fillerList: Set<String> = [
        "eigentlich", "irgendwie", "halt", "quasi", "sozusagen", "wirklich", "einfach", "eben", "ja", "mal",
        "eh", "gewissermaßen", "durchaus", "ziemlich", "echt", "total", "letztendlich", "letztlich",
        "praktisch", "grundsätzlich", "absolut", "sicherlich", "natürlich", "irgendwo", "schlichtweg"
    ]

    private static func fillers(in words: [String]) -> [WordFrequency] {
        var counts: [String: Int] = [:]
        for word in words where fillerList.contains(word) { counts[word, default: 0] += 1 }
        return sorted(counts)
    }

    static let stopwords: Set<String> = [
        "aber", "alle", "allem", "allen", "aller", "alles", "also", "anderen", "auch", "auf", "aus", "bei", "beim",
        "bin", "bist", "dabei", "damit", "dann", "darauf", "darum", "das", "dass", "dein", "deine", "dem", "den",
        "denn", "der", "des", "dich", "die", "dies", "diese", "diesem", "diesen", "dieser", "dieses", "doch", "dort",
        "durch", "ein", "eine", "einem", "einen", "einer", "eines", "einmal", "etwas", "euch", "euer", "für",
        "gegen", "habe", "haben", "hast", "hat", "hatte", "hatten", "hier", "ihm", "ihn", "ihr", "ihre", "ihrem",
        "ihren", "ihrer", "immer", "jetzt", "kann", "kannst", "kein", "keine", "können", "machen", "macht",
        "mein", "meine", "meinem", "meinen", "meiner", "mich", "mir", "mit", "muss", "nach", "nicht", "nichts",
        "noch", "nur", "oder", "ohne", "schon", "sehr", "sein", "seine", "seinem", "seinen", "seiner", "selbst",
        "sich", "sie", "sind", "soll", "sollte", "sondern", "über", "um", "und", "uns", "unser", "unsere",
        "unter", "viel", "viele", "vom", "von", "vor", "war", "waren", "warst", "was", "weil", "weiter", "wenn",
        "werde", "werden", "wieder", "will", "wir", "wird", "wirst", "wie", "wo", "wurde", "wurden", "würde",
        "zum", "zur", "zwischen", "etwa", "mehr", "ganz", "gibt", "gab", "geht",
        "ging", "kam", "kommt", "darf", "möchte", "sollten", "könnte", "hätte", "wäre", "bis", "seit"
    ]

    private static func repetitions(in words: [String]) -> [WordFrequency] {
        var positions: [String: [Int]] = [:]
        for (index, word) in words.enumerated()
        where word.count >= 4 && !stopwords.contains(word) && !fillerList.contains(word) && !word.allSatisfy(\.isNumber) {
            positions[word, default: []].append(index)
        }
        var counts: [String: Int] = [:]
        for (word, list) in positions where list.count >= repetitionMinimum {
            let lastStart = list.count - repetitionMinimum
            let clustered = (0...lastStart).contains { list[$0 + repetitionMinimum - 1] - list[$0] < repetitionWindow }
            if clustered { counts[word] = list.count }
        }
        return sorted(counts)
    }

    private static let werdenForms: Set<String> = [
        "werde", "wirst", "wird", "werden", "werdet", "wurde", "wurdest", "wurden", "wurdet", "worden"
    ]

    /// Grob: eine Form von „werden“ plus ein Partizip auf ge…t/ge…en (oder „worden“).
    private static func isPassive(_ words: [String]) -> Bool {
        let lowered = words.map { $0.lowercased() }
        guard lowered.contains(where: werdenForms.contains) else { return false }
        if lowered.contains("worden") { return true }
        return lowered.contains { word in
            word.count >= 5 && word.hasPrefix("ge") && (word.hasSuffix("t") || word.hasSuffix("en"))
                && !werdenForms.contains(word)
        }
    }

    private static func sorted(_ counts: [String: Int]) -> [WordFrequency] {
        counts.map { WordFrequency(word: $0.key, count: $0.value) }
            .sorted { $0.count == $1.count ? $0.word < $1.word : $0.count > $1.count }
    }
}
