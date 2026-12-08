import Foundation
import KopfstimmeKit

extension Draft {
    /// Reifestufe für die Liste „Texte“ – immer abgeleitet, nie gespeichert (kein CloudKit-Feld).
    var maturity: Maturity {
        Maturity.classify(isPublished: phase == .published,
                          isScheduled: phase == .scheduled,
                          isPlanned: plannedDate != nil,
                          isInWordPress: phase == .inWordPress || wpPostID != nil,
                          hasTitle: title.nonEmpty != nil,
                          wordCount: maturityWordCount)
    }

    /// Wörter des Textes – bei leerem Text die der Gedanken bzw. Stichpunkte (alte Ideen und Briefings).
    /// Zählt höchstens bis zur obersten Schwelle der Reifestufen: Die Liste rechnet das bei jeder Änderung für alle
    /// Texte neu, mehr als „mindestens N Wörter“ braucht sie nicht.
    var maturityWordCount: Int {
        let limit = Self.maturityWordLimit
        if let text = MarkdownTools.strippingLeadingTitle(markdown).nonEmpty {
            return PublishCheck.wordCount(text, upTo: limit)
        }
        if let thoughts = effectiveThoughts.nonEmpty { return PublishCheck.wordCount(thoughts, upTo: limit) }
        return PublishCheck.wordCount(notes, upTo: limit)
    }

    /// Ab so vielen Wörtern ändert sich an der Reifestufe nichts mehr („Bereit“ braucht 300).
    static let maturityWordLimit = 300

    /// Höchstens so viele Zeichen liest die Listenvorschau – sie zeigt ohnehin nur zwei Zeilen.
    static let previewSourceLimit = 1000

    /// Kurzer Ausschnitt für die Listenzeile: Anfang des Textes (ohne Markdown-Zeichen, Fotos und Titel),
    /// sonst Gedanken bzw. Stichpunkte. Leer, wenn es nichts gibt, was nicht schon im Titel steht.
    var listPreview: String {
        let full = MarkdownTools.strippingLeadingTitle(String(markdown.prefix(Self.previewSourceLimit + 200))).nonEmpty
            ?? effectiveThoughts.nonEmpty
            ?? notes.nonEmpty
            ?? ""
        let source = String(full.prefix(Self.previewSourceLimit))
        let plain = Self.plainPreview(of: source, limit: 600)
        // Ohne Titel und Thema ist der erste Satz schon der Zeilentitel – dann erst danach weiterlesen.
        guard title.nonEmpty == nil, topic.nonEmpty == nil else { return Self.plainPreview(of: plain) }
        return Self.plainPreview(of: Self.droppingFirstSentence(plain))
    }

    /// Alles nach dem ersten Satz (wie `Draft.topic(from:)` ihn abgrenzt), ohne führenden Leerraum.
    nonisolated static func droppingFirstSentence(_ text: String) -> String {
        guard let end = text.firstIndex(where: { ".!?\n".contains($0) }) else { return "" }
        return String(text[text.index(after: end)...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Markdown grob zu Fließtext: Bildzeilen raus, Überschriften-/Listen-/Hervorhebungszeichen weg, Links zu ihrem Text,
    /// höchstens 160 Zeichen.
    nonisolated static func plainPreview(of markdown: String, limit: Int = 160) -> String {
        var lines: [String] = []
        for raw in markdown.split(separator: "\n", omittingEmptySubsequences: true) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("![") || line == "---" { continue }
            while let first = line.first, "#>-*+".contains(first) {
                line.removeFirst()
                line = line.trimmingCharacters(in: .whitespaces)
            }
            if !line.isEmpty { lines.append(line) }
        }
        var text = lines.joined(separator: " ")
        // [Text](URL) → Text
        text = text.replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
        text = text.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "`", with: "")
        guard text.count > limit else { return text }
        let cut = text.prefix(limit - 1)
        if let space = cut.lastIndex(of: " ") { return String(cut[..<space]) + "…" }
        return String(cut) + "…"
    }

    /// Neuer Text aus einem gesprochenen bzw. geteilten Text (Schnellerfassung, Kurzbefehl): Das Gesagte ist der
    /// Anfang des Textes – kein Titel, kein Briefing. Ordnen und Ausformulieren übernimmst du mit Claude.
    static func text(fromTranscript transcript: String) -> Draft {
        let draft = Draft(phase: .editing)
        draft.markdown = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        return draft
    }

    /// Noch ein Text ohne Inhalt in Text oder Notizen? Dann zeigt die Schreibfläche „Aus Notizen anfangen“ nicht.
    var hasNotesMaterial: Bool {
        effectiveThoughts.nonEmpty != nil || topic.nonEmpty != nil || notes.nonEmpty != nil
            || personalMoment.nonEmpty != nil || linksText.nonEmpty != nil
    }

    /// Phase eines Textes, in dem gerade getippt wurde: Aus Idee, Briefing und Gliederung wird „Feinschliff“, sobald
    /// Text da ist. Alles andere (WordPress-Zustände, laufendes Schreiben) bleibt.
    nonisolated static func phaseAfterTyping(_ phase: Phase, hasText: Bool) -> Phase {
        guard hasText else { return phase }
        switch phase {
        case .idea, .briefing, .outline: return .editing
        default: return phase
        }
    }
}
