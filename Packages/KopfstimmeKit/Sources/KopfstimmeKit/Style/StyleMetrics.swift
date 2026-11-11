import Foundation

/// Ein Beitrag in der für Messungen nötigen Form (entkoppelt von `WPPost`, damit testbar).
struct PostSample: Sendable, Equatable {
    var id: Int
    var title: String
    var plainText: String
    var contentRaw: String
    var date: Date?
    var categories: [Int]

    var wordCount: Int { TextTools.wordCount(plainText) }

    /// Anzahl Zwischenüberschriften (h2–h4) im Block-HTML; Fallback: Markdown-Überschriften.
    var headingCount: Int {
        let html = ["<h2", "<h3", "<h4"].reduce(0) { $0 + TextTools.occurrences(of: $1, in: contentRaw) }
        if html > 0 { return html }
        return contentRaw.components(separatedBy: "\n").filter { $0.hasPrefix("## ") || $0.hasPrefix("### ") }.count
    }

    /// Anzahl Absätze: `<p>`/`<p …>` im HTML, sonst Leerzeilen-getrennte Blöcke im Klartext.
    var paragraphCount: Int {
        let html = TextTools.occurrences(of: "<p>", in: contentRaw) + TextTools.occurrences(of: "<p ", in: contentRaw)
        if html > 0 { return html }
        return plainText.components(separatedBy: "\n\n")
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }
}

/// Lokal gemessene Stil-Kennzahlen, die dem Dossier-Prompt als harte Zahlen mitgegeben werden.
struct StyleMetrics: Sendable, Equatable {
    var postCount = 0
    var avgWordsPerPost = 0.0
    var avgSentenceLength = 0.0          // Wörter pro Satz
    var headingShare = 0.0               // Anteil Posts mit Zwischenüberschriften (0…1)
    var avgHeadingsPerPost = 0.0
    var avgParagraphsPerPost = 0.0
    var avgWordsPerParagraph = 0.0
    var exclamationsPer1000 = 0.0
    var questionsPer1000 = 0.0
    var dashesPer1000 = 0.0              // – — und " - "
    var emojisPer1000 = 0.0
    var ichPer1000 = 0.0                 // ich/mich/mir/mein…
    var duPer1000 = 0.0                  // du/dich/dir/dein…/euch

    static func compute(_ samples: [PostSample]) -> StyleMetrics {
        var m = StyleMetrics()
        let posts = samples.filter { $0.wordCount > 0 }
        guard !posts.isEmpty else { return m }
        m.postCount = posts.count

        var totalWords = 0, totalSentences = 0, withHeadings = 0, totalHeadings = 0, totalParagraphs = 0
        var exclamations = 0, questions = 0, dashes = 0, emojis = 0, ich = 0, du = 0
        let ichForms: Set<String> = ["ich", "mich", "mir", "mein", "meine", "meinem", "meinen", "meiner", "meins"]
        let duForms: Set<String> = ["du", "dich", "dir", "dein", "deine", "deinem", "deinen", "deiner", "euch", "euer", "eure"]

        for post in posts {
            let text = post.plainText
            totalWords += post.wordCount
            totalSentences += TextTools.sentenceCount(text)
            let headings = post.headingCount
            totalHeadings += headings
            if headings > 0 { withHeadings += 1 }
            totalParagraphs += post.paragraphCount
            for ch in text {
                switch ch {
                case "!": exclamations += 1
                case "?": questions += 1
                case "–", "—": dashes += 1
                default:
                    if ch.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) { emojis += 1 }
                }
            }
            dashes += TextTools.occurrences(of: " - ", in: text)
            for word in text.lowercased().split(whereSeparator: { !($0.isLetter) }) {
                let w = String(word)
                if ichForms.contains(w) { ich += 1 } else if duForms.contains(w) { du += 1 }
            }
        }

        let n = Double(posts.count)
        let words = Double(max(totalWords, 1))
        m.avgWordsPerPost = Double(totalWords) / n
        m.avgSentenceLength = Double(totalWords) / Double(max(totalSentences, 1))
        m.headingShare = Double(withHeadings) / n
        m.avgHeadingsPerPost = Double(totalHeadings) / n
        m.avgParagraphsPerPost = Double(totalParagraphs) / n
        m.avgWordsPerParagraph = Double(totalWords) / Double(max(totalParagraphs, 1))
        m.exclamationsPer1000 = Double(exclamations) / words * 1000
        m.questionsPer1000 = Double(questions) / words * 1000
        m.dashesPer1000 = Double(dashes) / words * 1000
        m.emojisPer1000 = Double(emojis) / words * 1000
        m.ichPer1000 = Double(ich) / words * 1000
        m.duPer1000 = Double(du) / words * 1000
        return m
    }

    /// Deutsche Tabelle für den Prompt.
    var promptText: String {
        func f(_ v: Double, _ digits: Int = 1) -> String {
            String(format: "%.\(digits)f", locale: Locale(identifier: "de_DE"), v)
        }
        return """
        - Ausgewertete Beiträge: \(postCount)
        - Ø Wörter pro Beitrag: \(f(avgWordsPerPost, 0))
        - Ø Satzlänge: \(f(avgSentenceLength)) Wörter (grobe Schätzung, Abkürzungen verfälschen leicht)
        - Anteil Beiträge mit Zwischenüberschriften: \(f(headingShare * 100, 0)) %
        - Ø Zwischenüberschriften pro Beitrag: \(f(avgHeadingsPerPost))
        - Ø Absätze pro Beitrag: \(f(avgParagraphsPerPost)) (Ø \(f(avgWordsPerParagraph, 0)) Wörter pro Absatz)
        - Ausrufezeichen pro 1.000 Wörter: \(f(exclamationsPer1000))
        - Fragezeichen pro 1.000 Wörter: \(f(questionsPer1000))
        - Gedankenstriche pro 1.000 Wörter: \(f(dashesPer1000))
        - Emojis pro 1.000 Wörter: \(f(emojisPer1000))
        - Ich-Formen pro 1.000 Wörter: \(f(ichPer1000))
        - Du-/Euch-Ansprache pro 1.000 Wörter: \(f(duPer1000))
        """
    }
}

/// Auswahl-Logik für Dossier-Korpus und Beispielposts.
enum PostSelection {

    /// Bis zu `limit` Beiträge: zuerst die neuesten (≈ 60 %), dann je Kategorie der neueste noch
    /// nicht gewählte Beitrag (Vielfalt), dann auffüllen mit den nächstneuesten.
    /// Beiträge unter `minWords` Wörtern werden ignoriert. Rückgabe: Indizes in `samples`, neueste zuerst.
    static func dossierCorpus(_ samples: [PostSample], limit: Int = 40, minWords: Int = 80) -> [Int] {
        let order = samples.indices
            .filter { samples[$0].wordCount >= minWords }
            .sorted { (samples[$0].date ?? .distantPast) > (samples[$1].date ?? .distantPast) }
        guard order.count > limit else { return order }

        var chosen: [Int] = Array(order.prefix(limit * 3 / 5))
        var chosenSet = Set(chosen)
        var coveredCategories = Set(chosen.flatMap { samples[$0].categories })

        for idx in order where chosen.count < limit && !chosenSet.contains(idx) {
            let newCategories = Set(samples[idx].categories).subtracting(coveredCategories)
            if !newCategories.isEmpty {
                chosen.append(idx); chosenSet.insert(idx)
                coveredCategories.formUnion(samples[idx].categories)
            }
        }
        for idx in order where chosen.count < limit && !chosenSet.contains(idx) {
            chosen.append(idx); chosenSet.insert(idx)
        }
        return chosen.sorted { (samples[$0].date ?? .distantPast) > (samples[$1].date ?? .distantPast) }
    }

    /// Drei repräsentative Beispiele: unter den 15 neuesten Beiträgen die längsten mit Zwischenüberschriften,
    /// aufgefüllt mit den längsten ohne. Rückgabe: Post-IDs.
    static func examplePostIDs(_ samples: [PostSample], count: Int = 3) -> [Int] {
        let recent = samples
            .filter { $0.wordCount >= 150 }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            .prefix(15)
        let withHeadings = recent.filter { $0.headingCount > 0 }.sorted { $0.wordCount > $1.wordCount }
        let without = recent.filter { $0.headingCount == 0 }.sorted { $0.wordCount > $1.wordCount }
        return Array((withHeadings + without).prefix(count).map(\.id))
    }
}
