import SwiftUI
import Accessibility

/// VoiceOver-Ansagen an einer Stelle: doppelte Ansagen (z. B. Editor und Status-Kapsel melden denselben
/// Schritt) werden kurz hintereinander verschluckt. Angesagt werden nur Übergänge – nie einzelne Tokens.
@MainActor
enum Announcer {
    private static var lastMessage = ""
    private static var lastDate = Date.distantPast
    /// Pipelines, bei denen gerade jemand auf „Stopp“ getippt hat – dann heißt das Ende „Gestoppt“, nicht „Fertig“.
    private static var stopRequests = Set<ObjectIdentifier>()

    static func announce(_ message: String,
                         priority: AttributeScopes.AccessibilityAttributes.AnnouncementPriorityAttribute.AnnouncementPriority = .default) {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let now = Date.now
        if text == lastMessage, now.timeIntervalSince(lastDate) < 2 { return }
        lastMessage = text
        lastDate = now
        var attributed = AttributedString(text)
        attributed.accessibilitySpeechAnnouncementPriority = priority
        AccessibilityNotification.Announcement(attributed).post()
    }

    /// Stoppt einen laufenden Schritt und merkt sich, dass der Nutzer das wollte.
    static func stop(_ pipeline: DraftPipeline) {
        stopRequests.insert(ObjectIdentifier(pipeline))
        pipeline.cancel()
    }

    fileprivate static func consumeStopRequest(_ pipeline: DraftPipeline) -> Bool {
        stopRequests.remove(ObjectIdentifier(pipeline)) != nil
    }
}

extension View {
    /// Sagt Beginn, Schrittwechsel und Ende eines KI-Schritts per VoiceOver an.
    func announcesProgress(of pipeline: DraftPipeline?) -> some View {
        modifier(PipelineAnnouncer(pipeline: pipeline))
    }
}

private struct PipelineAnnouncer: ViewModifier {
    let pipeline: DraftPipeline?

    private struct Snapshot: Equatable {
        var step: DraftPipeline.Step
        var progressText: String
        var hasUndo: Bool
    }

    private var snapshot: Snapshot? {
        guard let pipeline else { return nil }
        return Snapshot(step: pipeline.step, progressText: pipeline.progressText, hasUndo: pipeline.undoMarkdown != nil)
    }

    func body(content: Content) -> some View {
        content.onChange(of: snapshot) { old, new in
            guard let pipeline, let old, let new else { return }
            if let message = message(from: old, to: new, pipeline: pipeline) {
                Announcer.announce(message)
            }
        }
    }

    private func message(from old: Snapshot, to new: Snapshot, pipeline: DraftPipeline) -> String? {
        // Ende eines Schritts.
        if new.step == .idle, old.step != .idle {
            if Announcer.consumeStopRequest(pipeline) { return "Gestoppt." }
            if pipeline.errorMessage != nil { return nil }   // Der Fehler-Dialog spricht für sich.
            // Co-Autor-Schritte ändern den Text nicht – sie bringen einen Vorschlag.
            if old.step.isCoAuthorEdit || old.step == .asking {
                return pipeline.notice ?? Self.completion(after: old.step)
            }
            if new.hasUndo, old.step == .critiquing || !old.hasUndo {
                return "Neue Fassung übernommen – Rückgängig möglich."
            }
            return Self.completion(after: old.step)
        }
        // Beginn oder Wechsel des Schritts.
        if new.step != .idle, new.progressText != old.progressText, let text = new.progressText.nonEmpty {
            if old.step == .writing, new.step != .writing {
                return "Text steht. \(text)"
            }
            return text
        }
        // „Rückgängig“ wurde angetippt.
        if old.hasUndo, !new.hasUndo, new.step == .idle {
            return "Rückgängig gemacht – die alte Fassung ist zurück."
        }
        return nil
    }

    private static func completion(after step: DraftPipeline.Step) -> String {
        switch step {
        case .extracting: "Deine Gedanken sind sortiert."
        case .outlining: "Die Gliederung steht."
        case .writing: "Der Text steht."
        case .critiquing: "Stil-Check fertig."
        case .metadata: "Fertig – Titel, Tags und SEO stehen."
        case .rewriting, .organizing, .polishing, .integrating: "Claudes Vorschlag ist da – sieh ihn dir an."
        case .continuing: "Claude hat weitergeschrieben – der Vorschlag steht als Karte im Text."
        case .asking: "Claude hat Fragen zu deinem Text."
        case .uploading: "Ist in WordPress angekommen."
        case .publishing: "Erledigt – WordPress ist auf dem neuesten Stand."
        case .learning: "Gelernt – ich hab mir deine Korrekturen gemerkt."
        case .idle: "Fertig."
        }
    }
}
