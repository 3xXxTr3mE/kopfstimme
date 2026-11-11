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

    /// Hat Patrick den KI-Text seitdem verändert?
    var hasUserEdits: Bool {
        !aiMarkdown.isEmpty && aiMarkdown.trimmed != markdown.trimmed
    }

    /// Übernimmt die von Haiku erzeugten Metadaten, ohne Patricks eigene Eingaben zu überschreiben.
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
