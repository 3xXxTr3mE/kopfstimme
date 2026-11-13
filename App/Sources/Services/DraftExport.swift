import Foundation
import SwiftData
import CoreTransferable
import UniformTypeIdentifiers
import KopfstimmeKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension UTType {
    /// Markdown (systemweit deklariert als `net.daringfireball.markdown`); beim Teilen gibt es `.plainText` als Rückfall.
    static let kopfstimmeMarkdown = UTType(importedAs: "net.daringfireball.markdown", conformingTo: .plainText)
}

/// Export eines Entwurfs: Markdown mit YAML-Front-Matter, eigenständiges HTML (Fotos als data:-URLs)
/// und Gutenberg-Block-HTML zum Kopieren.
@MainActor
enum DraftExport {
    // MARK: Markdown

    /// Markdown mit Front-Matter. `kopfstimme-image://`-Bilder bekommen die WordPress-URL des Anhangs; Fotos,
    /// die noch nicht hochgeladen sind, werden durch einen Hinweis ersetzt (sie werden nicht mitexportiert).
    static func markdown(for draft: Draft) -> String {
        let body = replacingImageLinks(in: MarkdownTools.strippingLeadingTitle(draft.markdown), of: draft)
        var lines = ["---"]
        lines.append("title: \(yaml(draft.displayTitle))")
        if let slug = draft.slug.nonEmpty { lines.append("slug: \(yaml(slug))") }
        if draft.tags.isEmpty {
            lines.append("tags: []")
        } else {
            lines.append("tags:")
            lines.append(contentsOf: draft.tags.map { "  - \(yaml($0))" })
        }
        if let category = draft.category?.nonEmpty { lines.append("category: \(yaml(category))") }
        if let excerpt = draft.excerpt.nonEmpty { lines.append("excerpt: \(yaml(excerpt))") }
        if let description = draft.metaDescription.nonEmpty { lines.append("meta_description: \(yaml(description))") }
        lines.append("date: \(exportDate(for: draft).formatted(.iso8601))")
        lines.append("---")
        return lines.joined(separator: "\n") + "\n\n" + body.trimmed + "\n"
    }

    /// Erscheinungstermin, sonst Vormerkung, sonst Erstellung.
    private static func exportDate(for draft: Draft) -> Date {
        draft.scheduledAt ?? draft.plannedDate ?? draft.createdAt
    }

    /// YAML-String in doppelten Anführungszeichen (Backslash, Anführungszeichen und Zeilenumbrüche maskiert).
    private static func yaml(_ text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "\"\(escaped)\""
    }

    /// `![Alt](kopfstimme-image://<id> "Unterschrift")` → WordPress-URL oder Hinweis-Platzhalter.
    private static func replacingImageLinks(in markdown: String, of draft: Draft) -> String {
        let urls: [String: String] = Dictionary(
            (draft.attachments ?? []).compactMap { attachment in
                let url = attachment.wpSourceURL?.nonEmpty ?? attachment.cachedMedia?.sourceURL.absoluteString
                return url.map { (attachment.id, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
        let pattern = #"!\[([^\]]*)\]\(kopfstimme-image://([^)\s]+)(?:\s+"([^"]*)")?\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return markdown }
        var text = markdown
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches.reversed() {
            guard let whole = Range(match.range, in: text),
                  let altRange = Range(match.range(at: 1), in: text),
                  let idRange = Range(match.range(at: 2), in: text) else { continue }
            let alt = String(text[altRange])
            let id = String(text[idRange])
            let caption = Range(match.range(at: 3), in: text).map { String(text[$0]) }
            let replacement: String
            if let url = urls[id] {
                let title = caption.map { " \"\($0)\"" } ?? ""
                replacement = "![\(alt)](\(url)\(title))"
            } else {
                let label = alt.nonEmpty ?? caption?.nonEmpty ?? "Foto"
                replacement = "*[Bild: \(label) – noch nicht in WordPress, nicht exportiert]*"
            }
            text.replaceSubrange(whole, with: replacement)
        }
        return text
    }

    // MARK: HTML

    /// Eigenständiges HTML wie in der Vorschau (Fotos als data:-URLs).
    static func html(for draft: Draft) -> String {
        PreviewHTML.make(for: draft)
    }

    // MARK: Gutenberg

    /// Block-HTML für den WordPress-Code-Editor. Fotos ohne WordPress-Upload fallen dabei weg.
    static func gutenberg(for draft: Draft) -> String {
        var media: [String: WPMedia] = [:]
        for attachment in draft.attachments ?? [] {
            if let cached = attachment.cachedMedia {
                media[attachment.id] = cached
            } else if let id = attachment.wpMediaID, let raw = attachment.wpSourceURL, let url = URL(string: raw) {
                media[attachment.id] = WPMedia(id: id, sourceURL: url)
            }
        }
        return Gutenberg.blocks(fromMarkdown: MarkdownTools.strippingLeadingTitle(draft.markdown), media: media)
    }

    /// Kopiert das Gutenberg-HTML in die Zwischenablage.
    static func copyGutenberg(for draft: Draft) {
        let html = gutenberg(for: draft)
        #if canImport(UIKit)
        UIPasteboard.general.string = html
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(html, forType: .string)
        #endif
    }

    // MARK: Dateiname

    /// Dateiname aus dem Slug, sonst aus dem Titel abgeleitet.
    static func filename(for draft: Draft, extension ext: String) -> String {
        let base = draft.slug.nonEmpty ?? slugify(draft.displayTitle)
        return "\(base.nonEmpty ?? "kopfstimme").\(ext)"
    }

    private static func slugify(_ text: String) -> String {
        let folded = text.lowercased()
            .replacingOccurrences(of: "ä", with: "ae")
            .replacingOccurrences(of: "ö", with: "oe")
            .replacingOccurrences(of: "ü", with: "ue")
            .replacingOccurrences(of: "ß", with: "ss")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "de_DE"))
        var result = ""
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar), scalar.isASCII {
                result.unicodeScalars.append(scalar)
            } else if !result.hasSuffix("-") {
                result += "-"
            }
        }
        return String(result.trimmingCharacters(in: CharacterSet(charactersIn: "-")).prefix(80))
    }
}

/// Teilbarer Export. Hält nur die (Sendable-)ID des Entwurfs; der Inhalt entsteht erst beim Teilen auf dem
/// MainActor – so wird das HTML mit eingebetteten Fotos nicht bei jedem Neuzeichnen der Symbolleiste gebaut.
struct DraftExportItem: Transferable, Sendable {
    enum Format: Sendable { case markdown, html }

    let draftID: PersistentIdentifier
    let format: Format
    let filename: String

    @MainActor
    init(draft: Draft, format: Format) {
        self.draftID = draft.persistentModelID
        self.format = format
        self.filename = DraftExport.filename(for: draft, extension: format == .markdown ? "md" : "html")
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .kopfstimmeMarkdown) { item in
            try await item.data(as: .markdown)
        }
        .exportingCondition { $0.format == .markdown }
        .suggestedFileName { $0.filename }

        DataRepresentation(exportedContentType: .html) { item in
            try await item.data(as: .html)
        }
        .exportingCondition { $0.format == .html }
        .suggestedFileName { $0.filename }

        // Rückfall für Ziele, die Markdown nicht kennen.
        DataRepresentation(exportedContentType: .plainText) { item in
            try await item.data(as: .markdown)
        }
        .exportingCondition { $0.format == .markdown }
        .suggestedFileName { $0.filename }
    }

    private func data(as format: Format) async throws -> Data {
        let id = draftID
        let text: String? = await MainActor.run {
            let context = ModelContainerFactory.shared.mainContext
            guard let draft = context.model(for: id) as? Draft, !draft.isDeleted else { return nil }
            return format == .markdown ? DraftExport.markdown(for: draft) : DraftExport.html(for: draft)
        }
        guard let text else { throw CocoaError(.fileNoSuchFile) }
        return Data(text.utf8)
    }
}
