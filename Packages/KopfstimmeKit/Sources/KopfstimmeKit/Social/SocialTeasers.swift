import Foundation

/// Ein Kanal, für den Kopfstimme einen Teaser zum fertigen Beitrag schreibt.
public enum SocialChannel: String, Sendable, Codable, CaseIterable, Identifiable {
    case mastodon, bluesky, instagram, newsletter

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .mastodon: return "Mastodon"
        case .bluesky: return "Bluesky"
        case .instagram: return "Instagram"
        case .newsletter: return "Newsletter"
        }
    }

    /// Zeichenlimit des Kanals (nil = ohne festes Limit).
    public var limit: Int? {
        switch self {
        case .mastodon: return 500
        case .bluesky: return 300
        case .instagram: return 2_200
        case .newsletter: return nil
        }
    }

    /// Ob der Link zum Beitrag in den Text gehört (Instagram: Links sind nicht klickbar).
    public var includesLink: Bool { self == .mastodon || self == .bluesky }
}

/// Fertige Teaser je Kanal – vom Nutzer bearbeitbar.
public struct SocialTeasers: Sendable, Codable, Equatable {
    public var mastodon: String
    public var bluesky: String
    public var instagram: String
    public var newsletter: String

    public init(mastodon: String, bluesky: String, instagram: String, newsletter: String) {
        self.mastodon = mastodon
        self.bluesky = bluesky
        self.instagram = instagram
        self.newsletter = newsletter
    }

    public subscript(channel: SocialChannel) -> String {
        get {
            switch channel {
            case .mastodon: return mastodon
            case .bluesky: return bluesky
            case .instagram: return instagram
            case .newsletter: return newsletter
            }
        }
        set {
            switch channel {
            case .mastodon: mastodon = newValue
            case .bluesky: bluesky = newValue
            case .instagram: instagram = newValue
            case .newsletter: newsletter = newValue
            }
        }
    }

    /// true, solange irgendwo noch der Platzhalter statt des echten Links steht.
    public var hasPlaceholder: Bool {
        SocialChannel.allCases.contains { self[$0].contains(SocialLimits.linkPlaceholder) }
    }

    /// Ersetzt den Platzhalter überall durch den echten Link.
    public func fillingLink(_ url: URL) -> SocialTeasers {
        var copy = self
        for channel in SocialChannel.allCases {
            copy[channel] = copy[channel].replacingOccurrences(of: SocialLimits.linkPlaceholder, with: url.absoluteString)
        }
        return copy
    }
}

/// Zeichen zählen und kürzen – so, wie die Plattformen zählen.
public enum SocialLimits {
    /// Steht im Text, solange der Beitrag noch keinen öffentlichen Link hat.
    public static let linkPlaceholder = "[Link zum Beitrag]"
    /// Mastodon zählt jeden Link pauschal mit 23 Zeichen.
    public static let mastodonURLLength = 23

    /// Länge so, wie die Plattform zählt: Bluesky (und die übrigen Kanäle) in Graphemen; Mastodon in
    /// Unicode-Codepoints, wie der Zähler im Mastodon-Webclient – ein Familien-Emoji zählt dort 7, nicht 1.
    /// Das ist die strengere Zählung und hält den Teaser sicher unter dem Limit. Links (und der Platzhalter)
    /// zählen bei Mastodon pauschal 23.
    public static func length(of text: String, for channel: SocialChannel) -> Int {
        guard channel == .mastodon else { return text.count }
        var total = text.unicodeScalars.count
        for range in linkRanges(in: text) {
            total += mastodonURLLength - text[range].unicodeScalars.count
        }
        return total
    }

    /// Verbleibende Zeichen (nil = kein Limit). Negativ, wenn zu lang.
    public static func remaining(_ text: String, for channel: SocialChannel) -> Int? {
        channel.limit.map { $0 - length(of: text, for: channel) }
    }

    public static func isWithinLimit(_ text: String, for channel: SocialChannel) -> Bool {
        (remaining(text, for: channel) ?? 0) >= 0
    }

    /// Kürzt auf höchstens `limit` Zeichen: am liebsten an einem Satzende (wenn dabei mindestens
    /// die Hälfte übrig bleibt), sonst an einer Wortgrenze mit „…“.
    /// Wie `shorten(_:toFit:)`, aber gemessen wie der Kanal zählt (Mastodon: Codepoints). Kürzt so lange
    /// nach, bis die Kanal-Länge passt.
    public static func shorten(_ text: String, toFit limit: Int, for channel: SocialChannel) -> String {
        var budget = limit
        var result = shorten(text, toFit: budget)
        var measured = length(of: result, for: channel)
        while budget > 0, measured > limit {
            // Grapheme-Budget im Verhältnis verkleinern (ein Emoji kann viele Codepoints haben), mindestens um 1.
            budget = min(budget - 1, budget * limit / measured)
            result = shorten(text, toFit: budget)
            measured = length(of: result, for: channel)
        }
        return budget > 0 ? result : ""
    }

    public static func shorten(_ text: String, toFit limit: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        guard limit > 1 else { return String(trimmed.prefix(max(limit, 0))) }
        let head = String(trimmed.prefix(limit))
        // Satzende innerhalb des Kopfs?
        if let end = head.lastIndex(where: { ".!?".contains($0) }) {
            let sentence = String(head[...end]).trimmingCharacters(in: .whitespacesAndNewlines)
            if sentence.count >= limit / 2 { return sentence }
        }
        // Wortgrenze mit Auslassungszeichen.
        let room = String(trimmed.prefix(limit - 1))
        var cut = room
        if let space = room.lastIndex(where: { $0.isWhitespace }), room.distance(from: room.startIndex, to: space) > 0 {
            cut = String(room[..<space])
        }
        cut = cut.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;:–-")))
        return cut + "…"
    }

    /// Bereiche von URLs und Platzhaltern im Text.
    static func linkRanges(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var searchStart = text.startIndex
        while let r = text.range(of: linkPlaceholder, range: searchStart..<text.endIndex) {
            ranges.append(r)
            searchStart = r.upperBound
        }
        if let regex = RegexText.regex(#"https?://[^\s<>\]\)]+"#, options: []) {
            let ns = NSRange(text.startIndex..., in: text)
            for match in regex.matches(in: text, range: ns) {
                if let r = Range(match.range, in: text) { ranges.append(r) }
            }
        }
        return ranges
    }
}

// MARK: - Antwort von Claude

/// Structured-Output-Antwort: Texte ohne Link und ohne Hashtags, die setzt das Kit selbst.
struct SocialTeasersWire: Decodable, Sendable, Equatable {
    var mastodon: String
    var bluesky: String
    var instagram: String
    var newsletter: String
    var hashtags: [String]

    /// Hashtags säubern: ohne Leerzeichen/Satzzeichen, mit #, ohne Dubletten (Groß/klein egal).
    static func cleanHashtags(_ raw: [String]) -> [String] {
        var result: [String] = []
        for tag in raw {
            let body = tag.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "_" }
            let word = String(String.UnicodeScalarView(body))
            guard !word.isEmpty, !result.contains(where: { $0.lowercased() == "#" + word.lowercased() }) else { continue }
            result.append("#" + word)
        }
        return result
    }

    /// Setzt Link und Hashtags und hält die Limits ein.
    func teasers(url: URL?) -> SocialTeasers {
        func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        let link = url?.absoluteString ?? SocialLimits.linkPlaceholder
        let tags = Self.cleanHashtags(hashtags)

        // Mastodon: Text, Link, 2–4 Hashtags.
        let mastoTags = tags.prefix(4).joined(separator: " ")
        let mastoTail = "\n\n" + link + (mastoTags.isEmpty ? "" : "\n\n" + mastoTags)
        let mastoReserve = SocialLimits.length(of: mastoTail, for: .mastodon)
        let mastoBody = SocialLimits.shorten(trim(mastodon), toFit: 500 - mastoReserve, for: .mastodon)

        // Bluesky: Text und Link (der Link zählt voll).
        let blueTail = "\n\n" + link
        let blueBody = SocialLimits.shorten(trim(bluesky), toFit: 300 - blueTail.count)

        // Instagram: Caption ohne Link, Hashtag-Block (bis 10).
        var caption = trim(instagram)
        if let u = url { caption = caption.replacingOccurrences(of: u.absoluteString, with: "") }
        let instaTags = tags.prefix(10).joined(separator: " ")
        let instaTail = instaTags.isEmpty ? "" : "\n\n" + instaTags
        let instaBody = SocialLimits.shorten(trim(caption), toFit: 2_200 - instaTail.count)

        return SocialTeasers(
            mastodon: mastoBody + mastoTail,
            bluesky: blueBody + blueTail,
            instagram: instaBody + instaTail,
            newsletter: trim(newsletter)
        )
    }
}
