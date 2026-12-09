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
    private var externalPresentation: Binding<Bool>?
    @State private var internalPresentation = false

    init(title: String = "Einsprechen", onTranscript: @escaping (String) -> Void) {
        self.title = title
        self.onTranscript = onTranscript
    }

    /// Von außen steuerbar (z. B. per Menübefehl „Idee einsprechen“).
    init(title: String = "Einsprechen", isPresented: Binding<Bool>, onTranscript: @escaping (String) -> Void) {
        self.title = title
        self.onTranscript = onTranscript
        self.externalPresentation = isPresented
    }

    private var isPresented: Binding<Bool> {
        externalPresentation ?? $internalPresentation
    }

    /// Zeigt im Sheet den Schalter „Mit Claude in Stichpunkte verwandeln“ (nur mit Claude-Key).
    func offersCleanup(_ offered: Bool = true) -> VoiceCaptureButton {
        var copy = self
        copy.cleanupOffered = offered
        return copy
    }

    var body: some View {
        Button {
            isPresented.wrappedValue = true
        } label: {
            Label(title, systemImage: "mic")
        }
        .accessibilityHint("Öffnet die Sprachaufnahme")
        .sheet(isPresented: isPresented) {
            VoiceCaptureSheet(title: title, offersCleanup: cleanupOffered, onTranscript: onTranscript)
                .measuresDisplayFold()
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
    @State private var confirmDiscard = false
    /// Gerade beim Übernehmen/Verwerfen – dann keine „Aufnahme beendet“-Ansage mehr.
    @State private var isClosing = false
    @AccessibilityFocusState private var transcriptFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("voiceCleanupEnabled") private var cleanupEnabled = false
    @ScaledMetric(relativeTo: .largeTitle) private var recordSize: CGFloat = 68

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                statusLine

                transcriptBox

                HStack(spacing: 12) {
                    VoiceLevelBars(levels: recorder.levels, isActive: recorder.isRecording)
                    Text(Self.format(recorder.elapsed))
                        .font(.sans(.body).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Aufnahmedauer \(Self.format(recorder.elapsed)) von 10:00")
                }

                recordButton

                if offersCleanup && app.claude != nil {
                    Toggle("Mit Claude in Stichpunkte verwandeln", isOn: $cleanupEnabled)
                        .font(.sans(.subheadline))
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
                        if recorder.transcript.trimmed.isEmpty {
                            discard()
                        } else {
                            confirmDiscard = true
                        }
                    }
                    .disabled(isTidying)
                    .confirmationDialog("Aufnahme verwerfen?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                        Button("Verwerfen", role: .destructive) { discard() }
                        Button("Weiter aufnehmen", role: .cancel) {}
                    } message: {
                        Text("Das bisher Gesagte ist dann weg.")
                    }
                    .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Übernehmen") {
                        Task { await accept() }
                    }
                    .disabled(!canAccept)
                    .buttonStyle(.hausschrift) // Blatt-Symbolleisten erben den Stil der Wurzel nicht
                }
            }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 440, idealWidth: 480, minHeight: 460, idealHeight: 520)
        #endif
        // Sobald etwas Gesagtes da ist, schließt nur „Übernehmen“ oder „Verwerfen“ – kein versehentliches
        // Wegwischen oder Esc, das bis zu zehn Minuten Diktat stillschweigend löscht.
        .interactiveDismissDisabled(recorder.isRecording || recorder.isBusy || isTidying
                                    || !recorder.transcript.trimmed.isEmpty)
        .onChange(of: recorder.isRecording || recorder.isBusy) { wasActive, isActive in
            // Aufnahme zu Ende (nicht während sie läuft – eine Ansage würde mittranskribiert).
            guard wasActive, !isActive, !isClosing, !recorder.hasFailed else { return }
            announceStop()
        }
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
                        .foregroundStyle(.secondary)
                } else {
                    Text(recorder.transcript)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            // Ein Element: „Mitschrift“ als Label, der gesagte Text als Wert.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Mitschrift")
            .accessibilityValue(transcriptAccessibilityValue)
            .accessibilityFocused($transcriptFocused)
        }
        .defaultScrollAnchor(.bottom)
        .frame(minHeight: 70, maxHeight: .infinity)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var transcriptAccessibilityValue: String {
        if isTidying { return "Claude macht Stichpunkte draus" }
        return recorder.transcript.trimmed.isEmpty ? "leer" : recorder.transcript
    }

    /// Status über der Mitschrift. Fehler: Text in Primärfarbe, nur das Symbol rot (Kontrast).
    @ViewBuilder
    private var statusLine: some View {
        Group {
            if recorder.hasFailed {
                Label {
                    Text(recorder.statusText).foregroundStyle(.primary)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
            } else {
                Text(recorder.statusText)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.sans(.subheadline))
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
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
                        // Auf hellen Akzenten (Dunkelmodus) wäre Weiß kaum zu sehen – Schrift passend zum Akzent.
                        .foregroundStyle(recorder.isRecording ? Color.white : Paper.onAccent)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: recordSize, height: recordSize)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .tint(recorder.isRecording ? .red : Paper.accent)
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

    private func discard() {
        isClosing = true
        recorder.cancel()
        dismiss()
    }

    /// Nach dem Stoppen: VoiceOver-Fokus auf die Mitschrift, danach (eingereiht) die Wortzahl ansagen.
    private func announceStop() {
        let words = recorder.transcript.split(whereSeparator: \.isWhitespace).count
        transcriptFocused = true
        let message = words == 0
            ? "Aufnahme beendet. Noch nichts mitgeschrieben."
            : "Aufnahme beendet. \(words) \(words == 1 ? "Wort" : "Wörter") in der Mitschrift."
        Announcer.announce(message, priority: .low)
    }

    private func accept() async {
        isClosing = true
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule()
                    .fill(isActive ? Paper.accent : Color.secondary.opacity(0.35))
                    // Reduce Motion: ruhige, gleich hohe Balken statt zappelndem Pegel.
                    .frame(width: 3, height: reduceMotion ? (isActive ? 14 : 4) : max(4, CGFloat(levels[index]) * 36))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 40)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: levels)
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
