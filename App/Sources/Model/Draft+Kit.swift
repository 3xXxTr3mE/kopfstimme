import Foundation
import KopfstimmeKit

/// Brücken zwischen dem SwiftData-Modell und den Typen aus KopfstimmeKit.
extension Draft {
    var phase: Phase {
        get { Phase(rawValue: phaseRaw) ?? .briefing }
        set { phaseRaw = newValue.rawValue }
    }

    /// Setzen = deine Wahl (wird beim Sortieren nicht überschrieben). Programmatisch: `moodRaw`.
    var mood: Mood {
        get { Mood(rawValue: moodRaw) ?? .begeistert }
        set {
            moodRaw = newValue.rawValue
            markUserSet(.mood)
        }
    }

    /// Setzen = deine Wahl (wird beim Sortieren nicht überschrieben). Programmatisch: `lengthRaw`.
    var length: TargetLength {
        get { TargetLength(rawValue: lengthRaw) ?? .mittel }
        set {
            lengthRaw = newValue.rawValue
            markUserSet(.length)
        }
    }

    /// Von dir gesetzte Briefing-Felder.
    var userSetBriefingFields: Set<BriefingField> {
        get { BriefingField.decode(briefingUserFieldsRaw) }
        set { briefingUserFieldsRaw = BriefingField.encode(newValue) }
    }

    func markUserSet(_ field: BriefingField) {
        guard !userSetBriefingFields.contains(field) else { return }
        userSetBriefingFields.insert(field)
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

    /// Altbestand: Vorbelegung (Notizen bzw. Thema) einmalig als Gedanken übernehmen – gilt als schon sortiert
    /// (steht ja im Briefing), und das Herkunftsfeld als deins, damit Sortieren es nie leert. Beim Öffnen des
    /// Gedanken-Felds aufrufen; danach nur noch `thoughts` binden.
    func adoptThoughtsSeedIfNeeded(now: Date = Date()) {
        guard thoughts.nonEmpty == nil else { return }
        let seed = thoughtsSeed
        guard seed.nonEmpty != nil else { return }
        thoughts = seed
        thoughtsUpdatedAt = now
        thoughtsExtractedAt = now
        markUserSet(notes.nonEmpty != nil ? .notes : .topic)
    }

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
        let merged = ThoughtsLogic.merged(current: briefing, base: base ?? briefing, extraction: extraction,
                                          userSet: userSetBriefingFields)
        topic = merged.topic
        notes = merged.notes
        personalMoment = merged.personalMoment
        // Roh setzen – sonst gälten Claudes Vorschläge als deine Wahl.
        moodRaw = merged.mood.rawValue
        lengthRaw = merged.length.rawValue
        // Nur fehlende Links anhängen: eigene Zeilen (Kommentare, Adressen ohne Schema) bleiben stehen.
        linksText = ThoughtsLogic.addingLinks(merged.links, to: linksText)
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
    /// Anhänge werden **kopiert** (neue Objekte), sobald ihre Daten da sind – so kann das spätere Löschen von
    /// `other` (Cascade) sie auf keinem Gerät mitreißen, egal in welcher Reihenfolge iCloud die Änderungen
    /// einspielt. Nur Anhänge ohne geladene Daten werden umgehängt.
    /// Aufrufer: danach speichern, erst dann `other` löschen und erneut speichern.
    /// Überschrift für einen angehängten Text: sein Titel, sonst eine führende `# Titel`-Zeile; `nil` ohne beides.
    nonisolated static func attachedHeading(title: String, markdown: String) -> String? {
        if let title = title.nonEmpty?.trimmed { return title }
        guard markdown.hasPrefix("# ") else { return nil }
        let line = markdown.dropFirst(2).prefix { !$0.isNewline }
        return String(line).nonEmpty?.trimmed
    }

    func absorb(_ other: Draft) {
        guard other !== self else { return }
        // Geschriebener Text kommt ans Ende des eigenen Textes (eine Leerzeile dazwischen) – mit seinem Titel als
        // Zwischenüberschrift, sonst ginge der beim Löschen des angehängten Textes verloren.
        if let otherText = MarkdownTools.strippingLeadingTitle(other.markdown).nonEmpty?.trimmed {
            let own = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
            let heading = Draft.attachedHeading(title: other.title, markdown: other.markdown)
            let block = heading.map { "## \($0)\n\n\(otherText)" } ?? otherText
            markdown = own.isEmpty ? block : own + "\n\n" + block
            phase = Draft.phaseAfterTyping(phase, hasText: true)
        }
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
            let moved: DraftAttachment
            if let data = attachment.data {
                moved = DraftAttachment(kind: attachment.kind, mediaType: attachment.mediaType, data: data,
                                        filename: attachment.filename)
                moved.caption = attachment.caption
                moved.altText = attachment.altText
                moved.wpMediaID = attachment.wpMediaID
                moved.wpSourceURL = attachment.wpSourceURL
                moved.wpMediaJSON = attachment.wpMediaJSON
                modelContext?.insert(moved)
            } else {
                other.attachments?.removeAll { $0 === attachment }
                moved = attachment
            }
            moved.order = nextOrder
            nextOrder += 1
            moved.draft = self
            if attachments?.contains(where: { $0 === moved }) != true {
                attachments = (attachments ?? []) + [moved]
            }
        }
        updatedAt = Date()
    }
}

/// Briefing-Felder, die du selbst setzen kannst (siehe `Draft.userSetBriefingFields`).
enum BriefingField: String, Sendable, CaseIterable {
    case topic, notes, mood, length

    nonisolated static func decode(_ raw: String) -> Set<BriefingField> {
        Set(raw.split(separator: ",").compactMap { BriefingField(rawValue: String($0)) })
    }

    nonisolated static func encode(_ fields: Set<BriefingField>) -> String {
        fields.map(\.rawValue).sorted().joined(separator: ",")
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
    /// Von dir gesetzte Felder (`userSet`) werden nie geleert.
    nonisolated static func extractionBase(briefing: Briefing, thoughts: String,
                                           userSet: Set<BriefingField> = []) -> Briefing {
        var base = briefing
        if !userSet.contains(.notes), base.notes.trimmed == thoughts.trimmed { base.notes = "" }
        if !userSet.contains(.topic), base.topic.trimmed == Draft.topic(from: thoughts).trimmed { base.topic = "" }
        return base
    }

    /// Sortier-Ergebnis übernehmen, aber Felder, die seit `base` geändert wurden, behalten.
    /// Stimmung/Länge, die du selbst gewählt hast (`userSet`), bleiben immer.
    nonisolated static func merged(current: Briefing, base: Briefing, extraction: BriefingExtraction,
                                   userSet: Set<BriefingField> = []) -> Briefing {
        let proposed = extraction.briefing
        var result = current
        if current.topic == base.topic { result.topic = proposed.topic.nonEmpty ?? current.topic }
        if current.notes == base.notes { result.notes = proposed.notes.nonEmpty ?? current.notes }
        if current.personalMoment == base.personalMoment {
            result.personalMoment = proposed.personalMoment.nonEmpty ?? current.personalMoment
        }
        if extraction.moodDetected, current.mood == base.mood, !userSet.contains(.mood) { result.mood = proposed.mood }
        if current.length == base.length, !userSet.contains(.length) { result.length = proposed.length }
        if current.links == base.links { result.links = proposed.links }
        if current.category == base.category { result.category = proposed.category ?? current.category }
        return result
    }

    /// Hängt nur die Links an, die in `linksText` noch nicht als gültige URL stehen; alles andere bleibt Zeile für Zeile.
    nonisolated static func addingLinks(_ links: [URL], to linksText: String) -> String {
        func key(_ string: String) -> String {
            var s = string.trimmingCharacters(in: .whitespaces).lowercased()
            while s.hasSuffix("/") { s.removeLast() }
            return s
        }
        let present = Set(linksText.split(whereSeparator: \.isNewline).map { key(String($0)) })
        let missing = links.map(\.absoluteString).filter { !present.contains(key($0)) }
        guard !missing.isEmpty else { return linksText }
        return mergingLines(missing.joined(separator: "\n"), into: linksText)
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

/// Gehört ein Post in WordPress wirklich zu diesem Entwurf? Für Altbestand ohne Blog-Vermerk.
enum PostIdentity {
    /// Treffer, wenn Link (ohne Schema/Schrägstrich) gleich ist, der Slug im Link steckt oder ein Titel passt.
    nonisolated static func matches(remoteTitle: String, remoteLink: URL?, localTitles: [String],
                                    localLink: String?, localSlug: String) -> Bool {
        func linkKey(_ string: String) -> String {
            var s = string.lowercased()
            for prefix in ["https://", "http://"] where s.hasPrefix(prefix) { s.removeFirst(prefix.count) }
            if s.hasPrefix("www.") { s.removeFirst(4) }
            while s.hasSuffix("/") { s.removeLast() }
            return s
        }
        if let remoteLink, let localLink, !localLink.isEmpty,
           linkKey(remoteLink.absoluteString) == linkKey(localLink) { return true }
        let slug = localSlug.trimmingCharacters(in: .whitespaces).lowercased()
        if !slug.isEmpty, let path = remoteLink?.path().lowercased(),
           path.split(separator: "/").contains(where: { $0 == slug || $0.hasPrefix(slug + "-") }) { return true }
        let remote = remoteTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !remote.isEmpty else { return false }
        return localTitles.contains { title in
            let local = title.trimmingCharacters(in: .whitespacesAndNewlines)
            return !local.isEmpty && local.compare(remote, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
    }
}

// MARK: - Schreiben auf einem anderen Gerät

extension Draft {
    /// Ohne Lebenszeichen (`updatedAt`) so lange gilt ein fremder Schreibvorgang als hängengeblieben.
    nonisolated static let staleWritingInterval: TimeInterval = 10 * 60

    /// „Schreibt…“ ohne Lebenszeichen seit `staleWritingInterval`.
    func isWritingStale(now: Date = .now) -> Bool {
        phase == .writing && now.timeIntervalSince(updatedAt) > Self.staleWritingInterval
    }

    /// Ein anderes Gerät schreibt gerade (frisches Lebenszeichen) – hier nur lesen.
    /// Ohne Gerätevermerk (Altbestand) zählt jedes frische „Schreibt…“ als fremd; die eigene Pipeline prüft der Aufrufer.
    func isBeingWrittenElsewhere(now: Date = .now) -> Bool {
        phase == .writing && writingDeviceID != DeviceIdentity.id && !isWritingStale(now: now)
    }
}
