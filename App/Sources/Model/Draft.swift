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

    // Kopf ausleeren
    /// Lose, getippte oder diktierte Gedanken – Rohstoff fürs Briefing. Wird nie von der KI umgeschrieben.
    var thoughts: String = ""
    /// Zuletzt an `thoughts` geändert (Tippen, Diktat, beantwortete Rückfrage).
    var thoughtsUpdatedAt: Date?
    /// Zuletzt per „Gedanken sortieren“ ins Briefing übernommen.
    var thoughtsExtractedAt: Date?
    /// Letztes `BriefingExtraction` als JSON – offene Rückfragen (beantwortete werden daraus entfernt).
    var extractionData: Data?
    /// Briefing-Felder, die du selbst gesetzt hast (kommagetrennte `BriefingField`-Rohwerte). „Gedanken sortieren“
    /// überschreibt sie nicht – z. B. eine bewusst gewählte Stimmung oder eigene Notizen aus der Zeit vor den Gedanken.
    var briefingUserFieldsRaw: String = ""

    // KI-Ergebnisse
    var outlineData: Data?
    var markdown: String = ""
    /// Letzte KI-Fassung – Grundlage für „Aus meinen Korrekturen lernen“.
    var aiMarkdown: String = ""
    /// Text vor dem letzten „Neu schreiben“ – für „Rückgängig“ auch nach einem App-Neustart. Leer = nichts da.
    var previousMarkdown: String = ""
    /// Phase vor dem letzten Schreibvorgang (Rohwert), leer = unbekannt.
    var previousPhaseRaw: String = ""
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
    /// Ein Anlegen in WordPress wurde losgeschickt, die Antwort kam aber (noch) nicht an.
    /// Dann vor dem nächsten Anlegen erst nach dem Post suchen – sonst entstehen Duplikate.
    var wpCreatePending: Bool = false
    /// Slug, mit dem zuletzt angelegt wurde (Suchschlüssel für die Duplikat-Prüfung).
    var wpCreateSlug: String = ""
    /// Titel, mit dem zuletzt angelegt wurde (Fallback der Duplikat-Prüfung).
    var wpCreateTitle: String = ""
    var wpCreateStartedAt: Date?
    /// Host des Blogs (ohne `www.`, klein), zu dem `wpPostID`, `wpLink` und die Medien-IDs der Anhänge gehören.
    /// `nil` = unbekannt (Altbestand) – wird beim nächsten erfolgreichen Upload/Abgleich gesetzt.
    var wpSiteHost: String?
    /// Gerät, das gerade schreibt (`DeviceIdentity.id`), solange `phase == .writing`. Damit repariert der Start
    /// nur eigene hängengebliebene Schreibvorgänge – nicht die eines anderen Geräts, das per iCloud mitläuft.
    var writingDeviceID: String?
    var scheduledAt: Date?
    /// Vorgemerkter Erscheinungstag im Redaktionsplan (nur lokal – in WordPress noch nicht geplant).
    var plannedDate: Date?
    var costUSD: Double = 0

    @Relationship(deleteRule: .cascade, inverse: \DraftAttachment.draft)
    var attachments: [DraftAttachment]? = []

    init(phase: Phase = .briefing, topic: String = "") {
        self.id = UUID()
        self.createdAt = Date()
        self.updatedAt = Date()
        self.phaseRaw = phase.rawValue
        self.topic = topic
        // Getippte Ideen sind lose Gedanken – Rohstoff für „Gedanken sortieren“.
        if phase == .idea, !topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.thoughts = topic
            self.thoughtsUpdatedAt = Date()
        }
    }
}

extension Draft {
    /// Neue Idee aus einem gesprochenen/geschriebenen Text: Thema = erster Satz (≤ 60 Zeichen), Notizen = alles.
    /// Für ältere Wege (Ideen aus Gedanken); neue Schnellerfassungen nutzen `Draft.text(fromTranscript:)`.
    static func idea(fromTranscript transcript: String) -> Draft {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let draft = Draft(phase: .idea, topic: topic(from: text))
        draft.notes = text
        draft.thoughts = text
        draft.thoughtsUpdatedAt = Date()
        return draft
    }

    /// Erster Satz, höchstens 60 Zeichen (an einer Wortgrenze gekürzt).
    nonisolated static func topic(from transcript: String) -> String {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let terminators: Set<Character> = [".", "!", "?", "\n"]
        let firstSentence = text
            .split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { terminators.contains($0) })
            .first
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? text
        guard firstSentence.count > 60 else { return firstSentence }
        let cut = firstSentence.prefix(59)
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) >= 20 {
            return String(cut[..<space]) + "…"
        }
        return String(cut) + "…"
    }

    /// Noch eine lose Idee aus der Inbox – kein Entwurf.
    var isIdea: Bool { phaseRaw == Phase.idea.rawValue }
}
