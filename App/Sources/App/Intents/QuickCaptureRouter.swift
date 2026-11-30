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
    /// Das Fenster, das das Sheet zeigt (das zuletzt aktive) – bei mehreren Fenstern (iPad, Mac)
    /// sonst gleich mehrere Aufnahmen auf dasselbe Mikrofon.
    var presentingSceneID: UUID?
    /// Fehlermeldung, falls ein eingesprochener Gedanke nicht gespeichert werden konnte.
    var saveError: String?
    /// Der zuletzt per Schnellerfassung angelegte Entwurf (als Idee) – die Wurzel navigiert dorthin.
    /// Jede Erfassung liefert eine neue ID, `onChange` feuert also zuverlässig.
    private(set) var createdDraftID: UUID?
    /// Noch nicht angezeigte Hervorhebung in der Ideen-Inbox (iPhone). Wird vom Plan-Tab eingelöst.
    private(set) var pendingIdeaHighlight: UUID?

    /// Solange `false` (Start, Onboarding läuft), wird das Sheet nur vorgemerkt – zwei Sheets auf einmal
    /// würden sich gegenseitig blockieren.
    private var isCaptureAllowed = false
    private var isCapturePending = false
    /// Offene Fenster, zuletzt aktives zuletzt.
    private var sceneOrder: [UUID] = []

    func requestCapture() {
        claimPresentingScene()
        if isCaptureAllowed {
            isCapturePresented = true
        } else {
            isCapturePending = true
        }
    }

    /// Fenster erscheint – übernimmt das Sheet, wenn noch keins zuständig ist.
    func sceneAppeared(_ id: UUID) {
        if !sceneOrder.contains(id) { sceneOrder.append(id) }
        if presentingSceneID == nil { presentingSceneID = id }
    }

    /// Fenster wird aktiv – ein offenes Sheet bleibt aber in seinem Fenster.
    func sceneBecameActive(_ id: UUID) {
        sceneOrder.removeAll { $0 == id }
        sceneOrder.append(id)
        if !isCapturePresented || presentingSceneID == nil { presentingSceneID = id }
    }

    /// Fenster verschwindet (geschlossen): Zuständigkeit freigeben, damit das Sheet nicht ins Leere geht.
    func sceneDisappeared(_ id: UUID) {
        sceneOrder.removeAll { $0 == id }
        guard presentingSceneID == id else { return }
        presentingSceneID = sceneOrder.last
        // Ein Sheet, das in diesem Fenster offen war, ist mit ihm verschwunden.
        isCapturePresented = false
    }

    /// Stellt sicher, dass ein existierendes Fenster zuständig ist (sonst zeigte niemand das Sheet).
    private func claimPresentingScene() {
        if let current = presentingSceneID, sceneOrder.contains(current) { return }
        presentingSceneID = sceneOrder.last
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
}

/// Hängt das Schnellerfassungs-Sheet an den Fensterinhalt (in `KopfstimmeApp`, unabhängig von `RootView`).
struct QuickCaptureSheetModifier: ViewModifier {
    @Environment(QuickCaptureRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var sceneID = UUID()

    /// Nur das zuletzt aktive Fenster zeigt das Sheet.
    private var isPresented: Binding<Bool> {
        Binding(
            get: { router.isCapturePresented && router.presentingSceneID == sceneID },
            set: { newValue in
                guard router.presentingSceneID == sceneID else { return }
                router.isCapturePresented = newValue
            }
        )
    }

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: isPresented) {
                VoiceCaptureSheet(title: "Gedanke einsprechen", autoStart: true) { transcript in
                    createDraft(from: transcript)
                }
                .measuresDisplayFold()
            }
            .onAppear { router.sceneAppeared(sceneID) }
            .onDisappear { router.sceneDisappeared(sceneID) }
            .onChange(of: scenePhase, initial: true) { _, phase in
                // Ein offenes Sheet bleibt in seinem Fenster, auch wenn ein anderes aktiv wird.
                if phase == .active { router.sceneBecameActive(sceneID) }
            }
            .alert("Gedanke nicht gespeichert", isPresented: Binding(
                get: { router.saveError != nil && router.presentingSceneID == sceneID },
                set: { if !$0 { router.saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(router.saveError ?? "")
            }
    }

    private func createDraft(from transcript: String) {
        guard !transcript.trimmed.isEmpty else { return }
        // Landet als Idee in der Inbox – ausarbeiten oder einplanen kannst du später.
        let draft = Draft.idea(fromTranscript: transcript)
        context.insert(draft)
        do {
            try context.save()
        } catch {
            router.saveError = "Dein Gedanke ist noch da, konnte aber nicht dauerhaft gespeichert werden: \(error.localizedDescription)"
        }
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
