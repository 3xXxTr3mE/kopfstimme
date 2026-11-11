import Foundation
import SwiftData
import KopfstimmeKit

/// Ein Blogpost in Arbeit. CloudKit-tauglich: jede Eigenschaft hat einen Standardwert oder ist optional.
@Model
final class Draft {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    // Briefing
    var topic: String = ""
    var notes: String = ""
    var personalMoment: String = ""
    var moodRaw: String = Mood.begeistert.rawValue
    var lengthRaw: String = TargetLength.mittel.rawValue
    /// Ein Link pro Zeile.
    var linksText: String = ""
    var category: String?

    // KI-Ergebnisse
    var outlineData: Data?
    var markdown: String = ""
    /// Letzte KI-Fassung – Grundlage für „Aus meinen Korrekturen lernen“.
    var aiMarkdown: String = ""
    var critiqueData: Data?

    // Metadaten
    var title: String = ""
    var titleOptionsData: Data?
    var excerpt: String = ""
    var tagsText: String = ""
    var slug: String = ""
    var seoTitle: String = ""
    var metaDescription: String = ""

    // Status
    var phaseRaw: String = Phase.briefing.rawValue
    var wpPostID: Int?
    var wpLink: String?
    var scheduledAt: Date?
    var costUSD: Double = 0

    @Relationship(deleteRule: .cascade, inverse: \DraftAttachment.draft)
    var attachments: [DraftAttachment]? = []

    init(topic: String = "") {
        self.id = UUID()
        self.createdAt = Date()
        self.updatedAt = Date()
        self.topic = topic
    }
}
