import Foundation

/// TF-IDF + Kosinus-Ähnlichkeit, rein in Swift. Bewusst ohne Stemming – für die Auswahl von
/// 3 Beispielposts aus ein paar hundert Beiträgen reicht das völlig.
enum TextSimilarity {

    /// Ein zu durchsuchendes Dokument.
    struct Document: Sendable, Equatable {
        var title: String
        var text: String
        /// true, wenn das Dokument zur bevorzugten Kategorie gehört.
        var preferredCategory: Bool = false

        var isEmpty: Bool {
            title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// Gewicht der Titel-Tokens gegenüber Fließtext-Tokens.
    static let titleWeight: Double = 3
    /// Multiplikator + Bonus für die bevorzugte Kategorie.
    static let categoryFactor: Double = 1.25
    static let categoryBonus: Double = 0.05

    // MARK: Tokenizer

    /// Kleinschreibung, Unicode-normalisiert (ä bleibt ä, auch wenn zerlegt geliefert), trennt an allem,
    /// was kein Buchstabe/keine Ziffer ist. Verwirft Tokens < 2 Zeichen und Stoppwörter.
    static func tokenize(_ text: String) -> [String] {
        let normalized = text.precomposedStringWithCanonicalMapping.lowercased()
        var tokens: [String] = []
        var current = ""
        func flush() {
            if current.count >= 2, !stopwords.contains(current) { tokens.append(current) }
            current = ""
        }
        for ch in normalized {
            if ch.isLetter || ch.isNumber {
                current.append(ch)
            } else {
                flush()
            }
        }
        flush()
        return tokens
    }

    // MARK: Ranking

    /// Liefert Indizes der Dokumente, absteigend nach Ähnlichkeit. Leere Dokumente werden ausgelassen.
    /// Bei gleichem Score bleibt die ursprüngliche Reihenfolge erhalten (Aufrufer übergibt neueste zuerst).
    static func rank(queryTitle: String, queryText: String, documents: [Document]) -> [(index: Int, score: Double)] {
        let docTerms: [[String: Double]] = documents.map { termWeights(title: $0.title, text: $0.text) }
        let index = TFIDFIndex(termWeights: docTerms)
        let queryVector = index.vector(termWeights(title: queryTitle, text: queryText))

        var results: [(index: Int, score: Double)] = []
        for (i, doc) in documents.enumerated() where !doc.isEmpty {
            var score = queryVector.isEmpty ? 0 : TFIDFIndex.cosine(queryVector, index.vector(docTerms[i]))
            if doc.preferredCategory { score = score * categoryFactor + categoryBonus }
            results.append((i, score))
        }
        return results.enumerated()
            .sorted { lhs, rhs in
                lhs.element.score != rhs.element.score ? lhs.element.score > rhs.element.score : lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    /// Rohgewichte: Titel-Tokens zählen `titleWeight`-fach.
    static func termWeights(title: String, text: String) -> [String: Double] {
        var weights: [String: Double] = [:]
        for t in tokenize(title) { weights[t, default: 0] += titleWeight }
        for t in tokenize(text) { weights[t, default: 0] += 1 }
        return weights
    }

    // MARK: Stoppwörter (deutsch, plus ein paar Allerweltswörter aus Blogtexten)

    static let stopwords: Set<String> = [
        "aber", "alle", "allem", "allen", "aller", "alles", "also", "am", "an", "ander", "andere", "anderem",
        "anderen", "anderer", "anderes", "anders", "auch", "auf", "aus", "bei", "beim", "bin", "bis", "bist",
        "bereits", "bzw", "da", "dabei", "dadurch", "dafür", "dagegen", "daher", "damit", "dann", "daran",
        "darauf", "darin", "darum", "darüber", "das", "dass", "davon", "dazu", "dein", "deine", "deinem",
        "deinen", "deiner", "dem", "den", "denn", "der", "deren", "des", "dessen", "deshalb", "die", "dies",
        "diese", "diesem", "diesen", "dieser", "dieses", "dir", "dich", "doch", "dort", "du", "durch", "eben",
        "ein", "eine", "einem", "einen", "einer", "eines", "einfach", "einige", "einmal", "er", "es", "etwa",
        "etwas", "euch", "euer", "eure", "für", "gab", "gibt", "ganz", "gar", "gegen", "gewesen", "gerade",
        "hab", "habe", "haben", "hat", "hatte", "hätte", "hier", "hin", "hinter", "ich", "ihm", "ihn", "ihnen",
        "ihr", "ihre", "ihrem", "ihren", "ihrer", "im", "immer", "in", "ins", "ist", "ja", "jede", "jedem",
        "jeden", "jeder", "jedes", "jedoch", "jetzt", "kann", "kannst", "kaum", "kein", "keine", "keinem",
        "keinen", "keiner", "können", "könnte", "machen", "macht", "mal", "man", "manche", "mehr", "mein",
        "meine", "meinem", "meinen", "meiner", "mich", "mir", "mit", "muss", "musste", "nach", "nein", "nicht",
        "nichts", "noch", "nun", "nur", "ob", "oder", "ohne", "schon", "sehr", "sein", "seine", "seinem",
        "seinen", "seiner", "seit", "sich", "sie", "sind", "so", "sogar", "solche", "soll", "sollte", "sondern",
        "sowie", "statt", "über", "um", "und", "uns", "unser", "unsere", "unter", "viel", "viele", "vom", "von",
        "vor", "war", "waren", "warum", "was", "weil", "weiter", "welche", "welchem", "welchen", "welcher",
        "wenn", "wer", "werde", "werden", "wie", "wieder", "will", "wir", "wird", "wirklich", "wo", "wurde",
        "wurden", "zu", "zum", "zur", "zwar", "zwischen", "eigentlich", "natürlich", "irgendwie", "halt",
        "the", "and", "of", "to", "is", "it", "for", "on", "with", "this", "that"
    ]
}

/// IDF-Tabelle über einen Korpus und daraus abgeleitete, sublinear gewichtete TF-IDF-Vektoren.
struct TFIDFIndex: Sendable {
    let idf: [String: Double]
    let documentCount: Int

    init(termWeights: [[String: Double]]) {
        var df: [String: Int] = [:]
        for doc in termWeights {
            for term in doc.keys { df[term, default: 0] += 1 }
        }
        let n = Double(termWeights.count)
        documentCount = termWeights.count
        idf = df.mapValues { log((n + 1) / (Double($0) + 1)) + 1 }
    }

    /// Terme, die im Korpus nicht vorkommen, werden ignoriert.
    func vector(_ weights: [String: Double]) -> [String: Double] {
        var v: [String: Double] = [:]
        for (term, w) in weights where w > 0 {
            guard let idf = idf[term] else { continue }
            v[term] = (1 + log(max(w, 1))) * idf
        }
        return v
    }

    static func cosine(_ a: [String: Double], _ b: [String: Double]) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        let (small, large) = a.count <= b.count ? (a, b) : (b, a)
        var dot = 0.0
        for (term, value) in small { if let other = large[term] { dot += value * other } }
        let normA = sqrt(a.values.reduce(0) { $0 + $1 * $1 })
        let normB = sqrt(b.values.reduce(0) { $0 + $1 * $1 })
        guard normA > 0, normB > 0 else { return 0 }
        return dot / (normA * normB)
    }
}
