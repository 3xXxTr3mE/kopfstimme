import Foundation
import Observation
import SwiftUI
import SwiftData

/// Vermittelt die Schnellerfassung („Gedanke einsprechen“ per Aktionstaste, Siri, Kurzbefehle) an die Oberfläche.
/// Der App Intent setzt nur das Flag (bzw. merkt es vor, solange das Onboarding läuft); `QuickCaptureSheetModifier` zeigt daraufhin das Aufnahme-Sheet.
@Observable @MainActor
final class QuickCaptureRouter {
    static let shared = QuickCaptureRouter()

    /// Steuert das Aufnahme-Sheet über dem ganzen Fenster.
    var isCapturePresented = false
    /// Der zuletzt per Schnellerfassung angelegte Entwurf (als Idee) – die Wurzel navigiert dorthin.
    /// Jede Erfassung liefert eine neue ID, `onChange` feuert also zuverlässig.
    private(set) var createdDraftID: UUID?
    /// Noch nicht angezeigte Hervorhebung in der Ideen-Inbox (iPhone). Wird vom Plan-Tab eingelöst.
    private(set) var pendingIdeaHighlight: UUID?

    /// Solange `false` (Start, Onboarding läuft), wird das Sheet nur vorgemerkt – zwei Sheets auf einmal
    /// würden sich gegenseitig blockieren.
    private var isCaptureAllowed = false
    private var isCapturePending = false

    func requestCapture() {
        if isCaptureAllowed {
            isCapturePresented = true
        } else {
            isCapturePending = true
        }
    }

    /// Onboarding steht an – Aufnahme-Sheet zurückhalten.
    func holdCapture() {
        isCaptureAllowed = false
    }

    /// Kein (weiteres) Sheet im Weg – vorgemerkte Aufnahme jetzt zeigen.
    func releaseCapture() {
        isCaptureAllowed = true
        if isCapturePending {
            isCapturePending = false
            isCapturePresented = true
        }
    }

    func didCreateDraft(_ id: UUID) {
        createdDraftID = id
        pendingIdeaHighlight = id
    }

    /// Liefert die anstehende Hervorhebung genau einmal.
    func consumeIdeaHighlight() -> UUID? {
        defer { pendingIdeaHighlight = nil }
        return pendingIdeaHighlight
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
}

/// Hängt das Schnellerfassungs-Sheet an den Fensterinhalt (in `KopfstimmeApp`, unabhängig von `RootView`).
struct QuickCaptureSheetModifier: ViewModifier {
    @Environment(QuickCaptureRouter.self) private var router
    @Environment(\.modelContext) private var context

    func body(content: Content) -> some View {
        @Bindable var router = router
        content.sheet(isPresented: $router.isCapturePresented) {
            VoiceCaptureSheet(title: "Gedanke einsprechen", autoStart: true) { transcript in
                createDraft(from: transcript)
            }
        }
    }

    private func createDraft(from transcript: String) {
        let text = transcript.trimmed
        guard !text.isEmpty else { return }
        // Landet als Idee in der Inbox – ausarbeiten oder einplanen kannst du später.
        let draft = Draft(phase: .idea, topic: QuickCaptureRouter.topic(from: text))
        draft.notes = text
        context.insert(draft)
        try? context.save()
        router.didCreateDraft(draft.id)
    }
}

extension View {
    /// Zeigt das „Gedanke einsprechen“-Sheet, sobald der App Intent es anfordert.
    /// Muss innerhalb von `.environment(QuickCaptureRouter)` und `.environment(AppModel)` hängen.
    func quickCaptureSheet() -> some View {
        modifier(QuickCaptureSheetModifier())
    }
}
