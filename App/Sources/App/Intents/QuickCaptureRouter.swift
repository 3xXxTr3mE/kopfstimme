import Foundation
import Observation
import SwiftUI
import SwiftData

/// Vermittelt die Schnellerfassung („Gedanke einsprechen“ per Aktionstaste, Siri, Kurzbefehle) an die Oberfläche.
/// Der App Intent setzt nur das Flag; `QuickCaptureSheetModifier` zeigt daraufhin das Aufnahme-Sheet.
@Observable @MainActor
final class QuickCaptureRouter {
    static let shared = QuickCaptureRouter()

    /// Steuert das Aufnahme-Sheet über dem ganzen Fenster.
    var isCapturePresented = false
    /// Der zuletzt per Schnellerfassung angelegte Entwurf – Listen dürfen ihn auswählen/öffnen.
    private(set) var createdDraftID: UUID?

    func requestCapture() {
        isCapturePresented = true
    }

    func didCreateDraft(_ id: UUID) {
        createdDraftID = id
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
        let draft = Draft(topic: QuickCaptureRouter.topic(from: transcript))
        draft.notes = transcript
        draft.phase = .briefing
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
