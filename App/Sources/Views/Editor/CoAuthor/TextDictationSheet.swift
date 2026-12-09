import SwiftUI
import KopfstimmeKit

/// Diktat in den Text: Live-Text in Serifenschrift (das noch unsichere Ende gedimmt), Pegel, großer brauner
/// Knopf zum Beenden. Beim Fertigwerden baut Claude das Gesagte als Vorschlag in den Text ein
/// (leeres Blatt: Das Gesagte wird direkt der Text).
struct TextDictationSheet: View {
    /// Antwort auf diese Frage (optional) – steht als Bezugszeile oben.
    let question: TextQuestion?
    /// Gemessene Höhe des Fensters bzw. Displays, aus dem das Blatt kommt (Außendisplay des iPhone Duo, Querformat …).
    var containerHeight: CGFloat = 900
    /// Warum gerade nichts eingebaut werden kann (`nil` = geht) – wird beim Fertigwerden gezeigt.
    var busyReason: () -> String? = { nil }
    /// Fertig: Das Gesagte (getrimmt, nicht leer). `false` = nicht übernommen, das Blatt bleibt offen.
    let onFinish: (String) -> Bool
    /// Das Blatt verschwindet ohne Fertig/Verwerfen (z. B. beim Auf-/Zuklappen): Gesagtes retten.
    var onLost: (String) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Darunter reicht die halbe Höhe nicht: Neben Frage, Pegel und Knopf bliebe für das Gesagte nur eine Zeile.
    static let fullHeightBelow: CGFloat = 700

    /// Halbe Höhe nur, wo sie reicht – entschieden nach der *gemessenen* Höhe statt nach Size Class (das
    /// Außendisplay des iPhone Duo meldet keine kompakte Höhe) und bei Bedienungshilfe-Größen immer ganz.
    /// Einmal ganz, immer ganz: Die Wahl wechselt nur von halb nach ganz, nie zurück – sonst spränge das Blatt
    /// mitten im Diktat, wenn sich die Fensterhöhe ändert (Drehen, Stage Manager, Falz).
    @State private var fullHeightLatched = false

    private var needsFullHeight: Bool {
        dynamicTypeSize.isAccessibilitySize || fullHeightLatched || containerHeight < Self.fullHeightBelow
    }
    @State private var recorder = VoiceRecorder()
    @State private var confirmDiscard = false
    @State private var isClosing = false
    @State private var blockedNotice: String?
    @ScaledMetric(relativeTo: .largeTitle) private var orbSize: CGFloat = 84

    #if DEBUG
    /// Demo (`-demoDictation YES`): fester Beispieltext statt Mikrofon – für Screenshots ohne Ton.
    private let demoText: (settled: String, volatile: String)? = DemoData.showsDictation
        ? ("Beim ersten Spaziergang hatte ich die Kamera fast die ganze Zeit in der Tasche. Erst an der alten Brücke",
           " habe ich sie rausgeholt, weil das Licht")
        : nil
    #else
    private let demoText: (settled: String, volatile: String)? = nil
    #endif

    private var transcript: String { demoText.map { $0.settled + $0.volatile } ?? recorder.transcript }
    private var isRecording: Bool { demoText != nil || recorder.isRecording }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let question {
                            Text(verbatim: "Antwort auf: " + question.question)
                                .font(Paper.body(.subheadline, italic: true))
                                .foregroundStyle(Paper.inkSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        liveText
                        Color.clear.frame(height: 1).id("end")
                    }
                    .frame(maxWidth: 620, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity)
                }
                // Läuft mit: Kurzer Text steht oben, langer rollt ans Ende – auch wenn sich die Höhe des Blatts
                // ändert (Detent, Drehen, Falz) – und wird so nie angeschnitten.
                .defaultScrollAnchor(.top, for: .alignment)
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .defaultScrollAnchor(.bottom, for: .sizeChanges)
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: transcript) { proxy.scrollTo("end", anchor: .bottom) }
                .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            }
            .frame(minHeight: 0, maxHeight: .infinity)
            controls
        }
        .background(Paper.ground)
        .presentationDetents(needsFullHeight ? [.large] : [.medium, .large])
        .onChange(of: containerHeight, initial: true) { _, height in
            if height < Self.fullHeightBelow, !fullHeightLatched { fullHeightLatched = true }
        }
        .presentationBackground(Paper.ground)
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 540, minHeight: 440, idealHeight: 520)
        #endif
        .interactiveDismissDisabled(recorder.isRecording || recorder.isBusy || !recorder.transcript.trimmed.isEmpty)
        .sensoryFeedback(.impact, trigger: recorder.isRecording)
        .task {
            guard demoText == nil else { return }
            await recorder.start()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, recorder.isRecording {
                recorder.noteBackgroundStop()
                Task { await recorder.stop() }
            }
        }
        .onDisappear {
            // Ohne Fertig/Verwerfen verschwunden (Ansicht neu aufgebaut): Gesagtes nicht verlieren.
            if !isClosing, demoText == nil, let text = recorder.transcript.nonEmpty?.trimmed { onLost(text) }
            recorder.cancel()
        }
        .confirmationDialog("Diktat verwerfen?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Verwerfen", role: .destructive) { discard() }
            Button("Weiter sprechen", role: .cancel) {}
        } message: {
            Text("Das bisher Gesagte ist dann weg.")
        }
    }

    // MARK: Teile

    private var header: some View {
        HStack {
            Button("Verwerfen") {
                if recorder.transcript.trimmed.isEmpty { discard() } else { confirmDiscard = true }
            }
            .buttonStyle(.plain)
            .foregroundStyle(Paper.accentDeep)
            .frame(minHeight: 44)
            Spacer()
            Text(TextDictationSheet.format(recorder.elapsed))
                .font(.sans(.subheadline).monospacedDigit())
                .foregroundStyle(Paper.inkSecondary)
                .accessibilityLabel("Aufnahmedauer \(TextDictationSheet.format(recorder.elapsed))")
        }
        .padding(.horizontal, 24)
        .padding(.top, 14)
    }

    @ViewBuilder
    private var liveText: some View {
        let settled = demoText?.settled ?? recorder.settledTranscript
        let volatile = demoText?.volatile ?? recorder.volatileTranscript
        if settled.isEmpty && volatile.isEmpty {
            Text(recorder.hasFailed ? recorder.statusText : "Sprich einfach los – ich schreibe mit.")
                .font(Paper.body(.title3))
                .foregroundStyle(Paper.inkSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            (Text(settled).foregroundStyle(Paper.ink)
             + Text(settled.isEmpty || volatile.isEmpty || volatile.hasPrefix(" ") ? volatile : " " + volatile)
                .foregroundStyle(Paper.inkSecondary.opacity(0.7)))
                .font(Paper.body(.title3))
                .lineSpacing(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(transcript)
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            VoiceLevelBars(levels: recorder.levels, isActive: isRecording)
                .tint(Paper.accent)
                .padding(.horizontal, 40)

            Button {
                Task { await finish() }
            } label: {
                ZStack {
                    Circle().fill(Paper.accent)
                    Circle().strokeBorder(Paper.accentDeep.opacity(0.35), lineWidth: 6)
                    if recorder.isBusy {
                        ProgressView().tint(Paper.ground)
                    } else {
                        Image(systemName: isRecording ? "stop.fill" : "checkmark")
                            .font(.sans(.title, weight: .semibold))
                            .foregroundStyle(Paper.ground)
                    }
                }
                .frame(width: orbSize, height: orbSize)
                .scaleEffect(isRecording && !reduceMotion ? 1.0 : 0.96)
                .shadow(color: Paper.accent.opacity(0.35), radius: 14, y: 6)
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .disabled(recorder.isBusy || (!isRecording && transcript.trimmed.isEmpty))
            .accessibilityLabel(isRecording ? "Fertig – Diktat beenden" : "Übernehmen")
            .accessibilityHint(question == nil ? "Claude baut das Gesagte in deinen Text ein"
                                               : "Claude baut deine Antwort in den Text ein")
            .keyboardShortcut(.defaultAction)

            Label(recorder.usesOnDeviceRecognition
                  ? "Die Spracherkennung läuft auf deinem Gerät."
                  : "Die Spracherkennung läuft über Apple-Server – dein Gerät kann diese Sprache nicht selbst erkennen.",
                  systemImage: recorder.usesOnDeviceRecognition ? "lock.shield" : "network")
                .font(.sans(.caption))
                .foregroundStyle(Paper.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            if let notice = blockedNotice ?? recorder.notice {
                Text(notice).font(.sans(.caption)).foregroundStyle(Paper.removed)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 18)
    }

    // MARK: Aktionen

    private func finish() async {
        if recorder.isRecording { await recorder.stop() }
        let text = transcript.trimmed
        guard !text.isEmpty else { return }
        // Erst übergeben, dann schließen: Klappt es nicht, bleibt alles hier stehen.
        guard onFinish(text) else {
            blockedNotice = "\(busyReason() ?? "Gerade geht das nicht.") Dein Diktat bleibt hier – tipp gleich noch mal auf ✓."
            return
        }
        isClosing = true
        recorder.cancel()
        dismiss()
    }

    private func discard() {
        isClosing = true
        recorder.cancel()
        dismiss()
    }

    static func format(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
