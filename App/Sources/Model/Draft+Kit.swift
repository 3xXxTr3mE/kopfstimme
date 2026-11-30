import Foundation
import KopfstimmeKit

/// Brücken zwischen dem SwiftData-Modell und den Typen aus KopfstimmeKit.
extension Draft {
    var phase: Phase {
        get { Phase(rawValue: phaseRaw) ?? .briefing }
        set { phaseRaw = newValue.rawValue }
    }

    var mood: Mood {
        get { Mood(rawValue: moodRaw) ?? .begeistert }
        set { moodRaw = newValue.rawValue }
    }

    var length: TargetLength {
        get { TargetLength(rawValue: lengthRaw) ?? .mittel }
        set { lengthRaw = newValue.rawValue }
    }

    /// Gültige http(s)-Links aus `linksText`.
    var links: [URL] {
        linksText
            .split(whereSeparator: \.isNewline)
            .compactMap { line -> URL? in
                let text = String(line).trimmed
                guard let url = URL(string: text),
                      let scheme = url.scheme?.lowercased(),
                      scheme == "http" || scheme == "https" else { return nil }
                return url
            }
    }

    var briefing: Briefing {
        Briefing(topic: topic, notes: notes, personalMoment: personalMoment, mood: mood,
                 length: length, links: links, category: category)
    }

    var outline: Outline? {
        get { JSONCoding.decode(Outline.self, from: outlineData) }
        set { outlineData = JSONCoding.encode(newValue) }
    }

    var critique: Critique? {
        get { JSONCoding.decode(Critique.self, from: critiqueData) }
        set { critiqueData = JSONCoding.encode(newValue) }
    }

    var titleOptions: [String] {
        get { JSONCoding.decode([String].self, from: titleOptionsData) ?? [] }
        set { titleOptionsData = JSONCoding.encode(newValue) }
    }

    var tags: [String] {
        tagsText.split(separator: ",").map { String($0).trimmed }.filter { !$0.isEmpty }
    }

    var displayTitle: String {
        title.nonEmpty ?? topic.nonEmpty ?? "Neuer Post"
    }

    var sortedAttachments: [DraftAttachment] {
        (attachments ?? []).sorted { $0.order < $1.order }
    }

    var firstImage: DraftAttachment? {
        sortedAttachments.first { $0.kind == .image }
    }

    var briefingAttachments: [BriefingAttachment] {
        sortedAttachments.compactMap(\.briefingAttachment)
    }

    /// Hat die Autorin bzw. der Autor den KI-Text seitdem verändert?
    var hasUserEdits: Bool {
        !aiMarkdown.isEmpty && aiMarkdown.trimmed != markdown.trimmed
    }

    /// Übernimmt die von Haiku erzeugten Metadaten, ohne eigene Eingaben der Autorin bzw. des Autors zu überschreiben.
    func apply(_ metadata: PostMetadata) {
        titleOptions = metadata.titleOptions
        if title.nonEmpty == nil || title == outline?.title, let first = metadata.titleOptions.first {
            title = first
        }
        excerpt = metadata.excerpt
        tagsText = metadata.tags.joined(separator: ", ")
        if category == nil { category = metadata.category }
        // Liegt der Post schon in WordPress, bleibt seine URL, wie sie ist.
        if wpPostID == nil { slug = metadata.slug }
        seoTitle = metadata.seoTitle
        metaDescription = metadata.metaDescription
        for attachment in attachments ?? [] where attachment.altText.nonEmpty == nil {
            if let alt = metadata.altTexts[attachment.id] { attachment.altText = alt }
        }
    }
}

// MARK: - Kopf ausleeren

extension Draft {
    /// Letztes Ergebnis von „Gedanken sortieren“ (offene Rückfragen inklusive).
    var extraction: BriefingExtraction? {
        get { JSONCoding.decode(BriefingExtraction.self, from: extractionData) }
        set { extractionData = JSONCoding.encode(newValue) }
    }

    /// Noch nicht beantwortete Rückfragen (beantwortete/verworfene werden entfernt).
    var openQuestions: [FollowUpQuestion] { extraction?.questions ?? [] }

    /// Gibt es Gedanken, die seit dem letzten Sortieren dazugekommen sind?
    var hasUnsortedThoughts: Bool {
        ThoughtsLogic.isUnsorted(thoughts: thoughts, updatedAt: thoughtsUpdatedAt, extractedAt: thoughtsExtractedAt)
    }

    /// Vorbelegung für alte Ideen/Briefings ohne `thoughts` (Notizen, sonst Thema) – nicht persistiert.
    var thoughtsSeed: String { ThoughtsLogic.seed(phase: phase, notes: notes, topic: topic) }

    /// Was der Gedanken-Editor zeigt: die Gedanken, sonst die Vorbelegung.
    var effectiveThoughts: String { thoughts.nonEmpty != nil ? thoughts : thoughtsSeed }

    /// Gedanken setzen (z. B. aus dem Editor) und als geändert markieren. Ohne Änderung passiert nichts.
    func setThoughts(_ text: String) {
        guard text != thoughts else { return }
        thoughts = text
        thoughtsUpdatedAt = Date()
    }

    /// Hängt einen Block (Diktat, Getipptes) mit Leerzeile an die Gedanken an.
    func appendThoughts(_ text: String) {
        let base = thoughts.nonEmpty != nil ? thoughts : thoughtsSeed
        let merged = ThoughtsLogic.appending(text, to: base)
        guard merged != thoughts else { return }
        thoughts = merged
        thoughtsUpdatedAt = Date()
    }

    /// Übernimmt ein Sortier-Ergebnis. `base` = das Briefing, das ans Kit ging: Felder, die du seitdem selbst
    /// geändert hast, bleiben unangetastet. Stimmung nur, wenn Claude eine erkannt hat.
    func apply(_ extraction: BriefingExtraction, base: Briefing? = nil, at date: Date = Date()) {
        let merged = ThoughtsLogic.merged(current: briefing, base: base ?? briefing, extraction: extraction)
        topic = merged.topic
        notes = merged.notes
        personalMoment = merged.personalMoment
        mood = merged.mood
        length = merged.length
        if merged.links != links { linksText = merged.links.map(\.absoluteString).joined(separator: "\n") }
        category = merged.category
        self.extraction = extraction
        thoughtsExtractedAt = date
    }

    /// Beantwortet eine Rückfrage: „Frage/Antwort“ landet in den Gedanken, die Antwort im Zielfeld
    /// (Thema nur, wenn leer; Notizen als neuer Stichpunkt; persönlicher Moment angehängt). Die Frage ist danach weg.
    func answer(_ question: FollowUpQuestion, with text: String) {
        let answer = text.trimmed
        guard !answer.isEmpty else { return }
        let wasSorted = !hasUnsortedThoughts
        appendThoughts(ThoughtsLogic.answerBlock(question: question.text, answer: answer))
        // Die Antwort steht schon im Briefing – dadurch gelten die Gedanken nicht als unsortiert.
        if wasSorted { thoughtsExtractedAt = thoughtsUpdatedAt }
        let updated = ThoughtsLogic.applying(answer: answer, field: question.field, to: briefing)
        topic = updated.topic
        notes = updated.notes
        personalMoment = updated.personalMoment
        dismissQuestion(question)
    }

    /// Rückfrage ohne Antwort verwerfen.
    func dismissQuestion(_ question: FollowUpQuestion) {
        guard var current = extraction else { return }
        current.questions.removeAll { $0.id == question.id }
        extraction = current
    }

    /// Übernimmt Gedanken, Notizen, Links und Anhänge eines anderen Entwurfs (z. B. Idee in Entwurf ziehen).
    /// Das Löschen von `other` macht der Aufrufer – erst danach, die Anhänge hängen dann schon hier.
    func absorb(_ other: Draft) {
        guard other !== self else { return }
        let otherThoughts = other.effectiveThoughts
        if otherThoughts.nonEmpty != nil { appendThoughts(otherThoughts) }
        // Notizen einer Idee sind meist nur die Kopie ihrer Gedanken – dann nicht doppelt.
        if other.notes.nonEmpty != nil, other.notes.trimmed != otherThoughts.trimmed {
            notes = ThoughtsLogic.mergingLines(other.notes, into: notes)
        }
        if topic.nonEmpty == nil, let otherTopic = other.topic.nonEmpty { topic = otherTopic }
        if let moment = other.personalMoment.nonEmpty, !personalMoment.contains(moment.trimmed) {
            personalMoment = ThoughtsLogic.appending(moment, to: personalMoment, separator: "\n")
        }
        linksText = ThoughtsLogic.mergingLines(other.linksText, into: linksText)
        var nextOrder = ((attachments ?? []).map(\.order).max() ?? -1) + 1
        for attachment in other.sortedAttachments {
            other.attachments?.removeAll { $0 === attachment }
            attachment.order = nextOrder
            nextOrder += 1
            attachment.draft = self
            if attachments?.contains(where: { $0 === attachment }) != true {
                attachments = (attachments ?? []) + [attachment]
            }
        }
        updatedAt = Date()
    }
}

/// Reine Funktionen für „Kopf ausleeren“ – ohne SwiftData, damit sie sich isoliert testen lassen.
enum ThoughtsLogic {
    /// Hängt `block` mit Leerzeile (bzw. `separator`) an; leere Blöcke ändern nichts.
    nonisolated static func appending(_ block: String, to text: String, separator: String = "\n\n") -> String {
        let addition = block.trimmed
        guard !addition.isEmpty else { return text }
        let base = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return base.isEmpty ? addition : base + separator + addition
    }

    nonisolated static func isUnsorted(thoughts: String, updatedAt: Date?, extractedAt: Date?) -> Bool {
        guard !thoughts.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard let extractedAt else { return true }
        return extractedAt < (updatedAt ?? .distantPast)
    }

    /// Altbestand: Idee/Briefing ohne Gedanken → Notizen, sonst Thema. Spätere Phasen: nichts.
    nonisolated static func seed(phase: Phase, notes: String, topic: String) -> String {
        guard phase == .idea || phase == .briefing else { return "" }
        return notes.nonEmpty ?? topic.nonEmpty ?? ""
    }

    nonisolated static func answerBlock(question: String, answer: String) -> String {
        "Frage: \(question.trimmed)\nAntwort: \(answer.trimmed)"
    }

    /// Antwort ins Zielfeld: Thema nur, wenn leer; Notizen als neuer Stichpunkt; persönlicher Moment angehängt.
    nonisolated static func applying(answer: String, field: FollowUpQuestion.Field, to briefing: Briefing) -> Briefing {
        var result = briefing
        let text = answer.trimmed
        guard !text.isEmpty else { return result }
        switch field {
        case .topic:
            if result.topic.nonEmpty == nil { result.topic = text }
        case .notes:
            result.notes = appending("- " + text, to: result.notes, separator: "\n")
        case .personalMoment:
            result.personalMoment = appending(text, to: result.personalMoment, separator: " ")
        }
        return result
    }

    /// Was ans Kit als „vorhandenes Briefing“ geht: Bei frischen Ideen sind Thema und Notizen nur automatische
    /// Kopien der Gedanken – die sollen nicht als „deine Eingabe“ Vorrang bekommen.
    nonisolated static func extractionBase(briefing: Briefing, thoughts: String) -> Briefing {
        var base = briefing
        if base.notes.trimmed == thoughts.trimmed { base.notes = "" }
        if base.topic.trimmed == Draft.topic(from: thoughts).trimmed { base.topic = "" }
        return base
    }

    /// Sortier-Ergebnis übernehmen, aber Felder, die seit `base` geändert wurden, behalten.
    nonisolated static func merged(current: Briefing, base: Briefing, extraction: BriefingExtraction) -> Briefing {
        let proposed = extraction.briefing
        var result = current
        if current.topic == base.topic { result.topic = proposed.topic.nonEmpty ?? current.topic }
        if current.notes == base.notes { result.notes = proposed.notes.nonEmpty ?? current.notes }
        if current.personalMoment == base.personalMoment {
            result.personalMoment = proposed.personalMoment.nonEmpty ?? current.personalMoment
        }
        if extraction.moodDetected, current.mood == base.mood { result.mood = proposed.mood }
        if current.length == base.length { result.length = proposed.length }
        if current.links == base.links { result.links = proposed.links }
        if current.category == base.category { result.category = proposed.category ?? current.category }
        return result
    }

    /// Zeilen aus `addition` anhängen, die in `text` noch nicht vorkommen (Vergleich getrimmt, ohne Groß/klein).
    nonisolated static func mergingLines(_ addition: String, into text: String) -> String {
        func key(_ line: Substring) -> String { line.trimmingCharacters(in: .whitespaces).lowercased() }
        var seen = Set(text.split(whereSeparator: \.isNewline).map(key))
        var lines: [String] = []
        for line in addition.split(whereSeparator: \.isNewline) {
            let k = key(line)
            guard !k.isEmpty, !seen.contains(k) else { continue }
            seen.insert(k)
            lines.append(line.trimmingCharacters(in: .whitespaces))
        }
        guard !lines.isEmpty else { return text }
        return appending(lines.joined(separator: "\n"), to: text, separator: "\n")
    }
}
