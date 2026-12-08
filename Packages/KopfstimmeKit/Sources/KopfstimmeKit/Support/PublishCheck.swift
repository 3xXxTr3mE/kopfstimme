import Foundation

/// Ein Befund der Prüfung vor dem Senden. Nur Hinweis – blockiert nichts.
public struct PublishIssue: Sendable, Hashable, Identifiable {
    public enum Severity: String, Sendable, Hashable, Comparable {
        /// Sollte vor dem Veröffentlichen behoben werden.
        case warning
        /// Kann man so lassen, ist aber ein Blick wert.
        case hint

        public static func < (lhs: Severity, rhs: Severity) -> Bool {
            lhs == .warning && rhs == .hint
        }
    }

    public enum Kind: String, Sendable, Hashable, CaseIterable {
        case titleEmpty, titleTooLong
        case metaDescriptionEmpty, metaDescriptionTooLong
        case excerptEmpty
        case noCategory
        case slugInvalid, slugTooLong
        case imageWithoutAltText
        case missingImageReference
        case insecureLink
        case wordCountOffTarget
    }

    public var kind: Kind
    public var severity: Severity
    /// Deutsch, Du-Form, fertig zum Anzeigen.
    public var message: String
    public var id: Kind { kind }

    public init(kind: Kind, severity: Severity, message: String) {
        self.kind = kind
        self.severity = severity
        self.message = message
    }
}

/// Reine Prüfung eines Entwurfs vor dem Senden an WordPress (nur Foundation, ohne Seiteneffekte).
public enum PublishCheck {
    public static let titleLimit = 60
    public static let metaDescriptionLimit = 155
    public static let slugLimit = 75
    /// Erlaubte Abweichung der Wortzahl vom Ziel (30 %).
    public static let wordTolerance = 0.3
    /// Lesegeschwindigkeit für die Lesezeit.
    public static let wordsPerMinute = 200

    /// Befunde, Warnungen zuerst.
    /// - Parameters:
    ///   - categoryCount: Anzahl gewählter Kategorien (0 = keine).
    ///   - markdown: der Text (Bilder als `![Alt](kopfstimme-image://<id>)`).
    ///   - imageAttachmentIDs: IDs aller Bild-Anhänge des Entwurfs (die werden hochgeladen).
    ///   - attachmentIDsWithAltText: Anhänge, die einen Alt-Text haben. Ein nicht-leerer Alt-Text im Markdown zählt auch.
    ///   - targetWords: Zielwortzahl (`TargetLength.approxWords`), `nil` = nicht prüfen.
    public static func issues(title: String, metaDescription: String, excerpt: String, slug: String,
                              slugIsLocked: Bool, categoryCount: Int, markdown: String,
                              imageAttachmentIDs: [String], attachmentIDsWithAltText: Set<String>,
                              targetWords: Int?) -> [PublishIssue] {
        var result: [PublishIssue] = []

        // Titel
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanTitle.isEmpty {
            result.append(.init(kind: .titleEmpty, severity: .warning, message: "Dein Post hat noch keinen Titel."))
        } else if cleanTitle.count > titleLimit {
            result.append(.init(kind: .titleTooLong, severity: .hint,
                                message: "Der Titel hat \(cleanTitle.count) Zeichen – über \(titleLimit) wird er in Suchergebnissen abgeschnitten."))
        }

        // Meta-Beschreibung
        let cleanMeta = metaDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanMeta.isEmpty {
            result.append(.init(kind: .metaDescriptionEmpty, severity: .hint,
                                message: "Die Meta-Beschreibung fehlt noch."))
        } else if cleanMeta.count > metaDescriptionLimit {
            result.append(.init(kind: .metaDescriptionTooLong, severity: .hint,
                                message: "Die Meta-Beschreibung hat \(cleanMeta.count) Zeichen – mehr als \(metaDescriptionLimit) werden abgeschnitten."))
        }

        // Auszug und Kategorie
        if excerpt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.append(.init(kind: .excerptEmpty, severity: .hint, message: "Der Auszug ist noch leer."))
        }
        if categoryCount <= 0 {
            result.append(.init(kind: .noCategory, severity: .hint, message: "Du hast noch keine Kategorie gewählt."))
        }

        // Slug – nur solange er noch änderbar ist.
        if !slugIsLocked {
            let cleanSlug = slug.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanSlug.isEmpty, !isCleanSlug(slug) {
                result.append(.init(kind: .slugInvalid, severity: .warning,
                                    message: "Im Slug stecken Umlaute, Großbuchstaben oder Leerzeichen – nimm besser nur a–z, 0–9 und Bindestriche."))
            }
            if cleanSlug.count > slugLimit {
                result.append(.init(kind: .slugTooLong, severity: .hint,
                                    message: "Der Slug hat \(cleanSlug.count) Zeichen – kürzer als \(slugLimit) liest er sich besser."))
            }
        }

        // Bilder
        let references = imageReferences(in: markdown)
        let referencedIDs = Set(references.map(\.id))
        let altFromMarkdown = Set(references.filter { !$0.alt.trimmingCharacters(in: .whitespaces).isEmpty }.map(\.id))
        let withoutAlt = imageAttachmentIDs.filter { id in
            !attachmentIDsWithAltText.contains(id) && !altFromMarkdown.contains(id)
        }
        if !withoutAlt.isEmpty {
            let message = withoutAlt.count == 1
                ? "Ein Bild hat noch keinen Alt-Text."
                : "\(withoutAlt.count) Bilder haben noch keinen Alt-Text."
            result.append(.init(kind: .imageWithoutAltText, severity: .warning, message: message))
        }
        let known = Set(imageAttachmentIDs)
        let missing = referencedIDs.subtracting(known)
        if !missing.isEmpty {
            let message = missing.count == 1
                ? "Im Text steht ein Bild, das es nicht mehr gibt – es fällt beim Senden weg."
                : "Im Text stehen \(missing.count) Bilder, die es nicht mehr gibt – sie fallen beim Senden weg."
            result.append(.init(kind: .missingImageReference, severity: .warning, message: message))
        }

        // Unsichere Links
        let insecure = insecureLinkCount(in: markdown)
        if insecure > 0 {
            let message = insecure == 1
                ? "Ein Link geht noch auf http:// – nimm wenn möglich https://."
                : "\(insecure) Links gehen noch auf http:// – nimm wenn möglich https://."
            result.append(.init(kind: .insecureLink, severity: .hint, message: message))
        }

        // Länge
        if let targetWords, targetWords > 0 {
            let words = wordCount(markdown)
            let deviation = Double(words - targetWords) / Double(targetWords)
            if abs(deviation) > wordTolerance {
                let percent = Int((abs(deviation) * 100).rounded())
                let direction = deviation > 0 ? "länger" : "kürzer"
                result.append(.init(kind: .wordCountOffTarget, severity: .hint,
                                    message: "Mit \(words) Wörtern ist der Text \(percent) % \(direction) als geplant (ca. \(targetWords))."))
            }
        }

        // Stabil sortieren: Warnungen zuerst, sonst Reihenfolge der Prüfungen.
        return result.enumerated()
            .sorted { lhs, rhs in
                lhs.element.severity == rhs.element.severity
                    ? lhs.offset < rhs.offset
                    : lhs.element.severity < rhs.element.severity
            }
            .map(\.element)
    }

    // MARK: Einzelne Helfer (öffentlich, damit die App dieselben Regeln nutzt)

    /// Wörter wie in der App gezählt: alles zwischen Leerraum.
    public static func wordCount(_ text: String) -> Int {
        text.split { $0.isWhitespace || $0.isNewline }.count
    }

    /// Wie `wordCount(_:)`, hört aber bei `limit` auf zu zählen – für Listen, die nur „mindestens N Wörter?“ wissen
    /// müssen und sonst bei jedem Tastendruck alle Texte ganz durchzählen würden.
    public static func wordCount(_ text: String, upTo limit: Int) -> Int {
        guard limit > 0 else { return 0 }
        var count = 0
        var inWord = false
        for character in text {
            if character.isWhitespace || character.isNewline {
                inWord = false
            } else if !inWord {
                inWord = true
                count += 1
                if count >= limit { return limit }
            }
        }
        return count
    }

    /// Lesezeit in Minuten (Wörter / 200, aufgerundet); 0 bei leerem Text.
    public static func readingMinutes(words: Int) -> Int {
        guard words > 0 else { return 0 }
        return (words + wordsPerMinute - 1) / wordsPerMinute
    }

    /// Nur Kleinbuchstaben a–z, Ziffern und Bindestriche.
    public static func isCleanSlug(_ slug: String) -> Bool {
        slug.unicodeScalars.allSatisfy { scalar in
            ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "-"
        }
    }

    /// `![Alt](kopfstimme-image://<id> "optionale Unterschrift")` im Markdown.
    public static func imageReferences(in markdown: String) -> [(alt: String, id: String)] {
        let pattern = #/!\[([^\]]*)\]\(\s*kopfstimme-image://([^)\s"]+)/#
        return markdown.matches(of: pattern).map { (alt: String($0.output.1), id: String($0.output.2)) }
    }

    /// Links mit `http://` – als Markdown-Linkziel `](http://…)`, Autolink `<http://…>` oder nackt im Text.
    public static func insecureLinkCount(in markdown: String) -> Int {
        markdown.matches(of: #/(?i)\bhttp://[^\s)>\]]+/#).count
    }
}
