import SwiftUI
import KopfstimmeKit

/// Wiederverwendbarer „Einsprechen“-Knopf: öffnet ein kompaktes Aufnahme-Sheet und liefert beim
/// Übernehmen den fertigen Text.
///
///     VoiceCaptureButton { text in notes += text }
///     VoiceCaptureButton(title: "Stichpunkte einsprechen") { … }.offersCleanup()
struct VoiceCaptureButton: View {
    private let title: String
    private let onTranscript: (String) -> Void
    private var cleanupOffered = false
    @State private var isPresented = false

    init(title: String = "Einsprechen", onTranscript: @escaping (String) -> Void) {
        self.title = title
        self.onTranscript = onTranscript
    }

    /// Zeigt im Sheet den Schalter „Mit Claude in Stichpunkte verwandeln“ (nur mit Claude-Key).
    func offersCleanup(_ offered: Bool = true) -> VoiceCaptureButton {
        var copy = self
        copy.cleanupOffered = offered
        return copy
    }

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Label(title, systemImage: "mic")
        }
        .accessibilityHint("Öffnet die Sprachaufnahme")
        .sheet(isPresented: $isPresented) {
            VoiceCaptureSheet(title: title, offersCleanup: cleanupOffered, onTranscript: onTranscript)
        }
    }
}

/// Das Aufnahme-Sheet: großer Aufnahmeknopf, Pegel, Zeit, Live-Text, „Verwerfen“ und „Übernehmen“.
struct VoiceCaptureSheet: View {
    let title: String
    var offersCleanup = false
    /// Startet die Aufnahme sofort (Schnellerfassung per Aktionstaste/Siri).
    var autoStart = false
    let onTranscript: (String) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var recorder = VoiceRecorder()
    @State private var isTidying = false
    @AppStorage("voiceCleanupEnabled") private var cleanupEnabled = false
    @ScaledMetric(relativeTo: .largeTitle) private var recordSize: CGFloat = 68

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text(recorder.statusText)
                    .font(.subheadline)
                    .foregroundStyle(recorder.hasFailed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.updatesFrequently)

                transcriptBox

                HStack(spacing: 12) {
                    VoiceLevelBars(levels: recorder.levels, isActive: recorder.isRecording)
                    Text(Self.format(recorder.elapsed))
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Aufnahmedauer \(Self.format(recorder.elapsed)) von 10:00")
                }

                recordButton

                if offersCleanup && app.claude != nil {
                    Toggle("Mit Claude in Stichpunkte verwandeln", isOn: $cleanupEnabled)
                        .font(.subheadline)
                        .disabled(isTidying)
                }
            }
            .padding()
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Verwerfen") {
                        recorder.cancel()
                        dismiss()
                    }
                    .disabled(isTidying)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") {
                        Task { await accept() }
                    }
                    .disabled(!canAccept)
                }
            }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 440, idealWidth: 480, minHeight: 460, idealHeight: 520)
        #endif
        .interactiveDismissDisabled(recorder.isRecording || recorder.isBusy || isTidying)
        .sensoryFeedback(.impact, trigger: recorder.isRecording)
        .task {
            if autoStart { await recorder.start() }
        }
        .onChange(of: scenePhase) { _, phase in
            // Ohne Audio-Hintergrundmodus nimmt iOS das Mikro ohnehin weg – lieber sauber stoppen,
            // damit Engine & Session frei sind und das bisher Gesagte bleibt.
            if phase == .background, recorder.isRecording {
                recorder.noteBackgroundStop()
                Task { await recorder.stop() }
            }
        }
        .onDisappear {
            recorder.cancel()
        }
    }

    // MARK: Teile

    private var transcriptBox: some View {
        ScrollView {
            Group {
                if isTidying {
                    Label("Claude macht Stichpunkte draus…", systemImage: "sparkles")
                        .foregroundStyle(.secondary)
                } else if recorder.transcript.isEmpty {
                    Text("Hier erscheint, was du sagst.")
                        .foregroundStyle(.tertiary)
                } else {
                    Text(recorder.transcript)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
        .defaultScrollAnchor(.bottom)
        .frame(minHeight: 70, maxHeight: .infinity)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityLabel("Mitschrift")
    }

    private var recordButton: some View {
        Button {
            Task { await toggleRecording() }
        } label: {
            Group {
                if recorder.isBusy {
                    ProgressView()
                } else {
                    Image(systemName: recorder.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: recordSize * 0.4, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: recordSize, height: recordSize)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .tint(recorder.isRecording ? .red : .accentColor)
        .disabled(recorder.isBusy || isTidying)
        .accessibilityLabel(recorder.isRecording ? "Aufnahme stoppen" : "Aufnahme starten")
    }

    // MARK: Aktionen

    private var canAccept: Bool {
        !isTidying && !recorder.isBusy && !recorder.transcript.trimmed.isEmpty
    }

    private func toggleRecording() async {
        if recorder.isRecording {
            await recorder.stop()
        } else {
            await recorder.start()
        }
    }

    private func accept() async {
        if recorder.isRecording { await recorder.stop() }
        let raw = recorder.transcript.trimmed
        guard !raw.isEmpty else { return }
        var result = raw
        if offersCleanup, cleanupEnabled, let claude = app.claude {
            isTidying = true
            result = await VoiceCleanup.bulletPoints(from: raw, using: claude)
            isTidying = false
        }
        onTranscript(result)
        recorder.cancel()
        dismiss()
    }

    static func format(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// Pegelbalken – reine Anzeige, für VoiceOver ausgeblendet.
struct VoiceLevelBars: View {
    let levels: [Float]
    let isActive: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule()
                    .fill(isActive ? Color.accentColor : Color.secondary.opacity(0.35))
                    .frame(width: 3, height: max(4, CGFloat(levels[index]) * 36))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 40)
        .animation(.easeOut(duration: 0.12), value: levels)
        .accessibilityHidden(true)
    }
}

extension String {
    /// Hängt gesprochenen Text als neuen Absatz an bestehenden Text an.
    func appendingVoiceText(_ text: String) -> String {
        let addition = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !addition.isEmpty else { return self }
        let existing = trimmingCharacters(in: .whitespacesAndNewlines)
        return existing.isEmpty ? addition : existing + "\n" + addition
    }
}
