import Foundation
import Observation
@preconcurrency import AVFoundation
@preconcurrency import Speech

/// Nimmt ein gesprochenes Briefing auf und schreibt live auf Deutsch mit – bevorzugt komplett auf dem Gerät
/// (`SpeechAnalyzer` + `SpeechTranscriber`, iOS/macOS 26), sonst mit `SFSpeechRecognizer`.
/// Mehrere Aufnahmen hintereinander hängen sich aneinander, bis du verwirfst.
@Observable @MainActor
final class VoiceRecorder {
    enum State: Equatable {
        case idle
        case preparing(String)
        case recording
        case finishing
        case failed(String)
    }

    /// Höchstens zehn Minuten pro Briefing (über alle Teilaufnahmen).
    nonisolated static let maxDuration: TimeInterval = 10 * 60
    nonisolated static let barCount = 32
    nonisolated static let locale = Locale(identifier: "de-DE")

    private(set) var state: State = .idle
    /// Pegel-Verlauf (0…1), ältester Wert zuerst – für die Balken.
    private(set) var levels: [Float] = Array(repeating: 0, count: 32)
    private(set) var elapsed: TimeInterval = 0
    private(set) var usesOnDeviceRecognition = true
    /// Hinweis nach automatischem Stopp (z. B. Zeitlimit).
    private(set) var notice: String?

    private var baseText = ""
    private var sessionCommitted = ""
    private var sessionVolatile = ""

    @ObservationIgnored private var sessionID = UUID()
    @ObservationIgnored private var capture: VoiceAudioCapture?
    @ObservationIgnored private var backend: (any VoiceTranscriptionBackend)?
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var recordingStartedAt = Date()
    @ObservationIgnored private var elapsedOffset: TimeInterval = 0
    @ObservationIgnored private var audioSessionActive = false

    init() {}

    /// Alles bisher Gesagte, inklusive des noch unsicheren Endes.
    var transcript: String { voiceJoined([baseText, sessionCommitted, sessionVolatile]) }
    /// Sicher Erkanntes (ohne das noch unsichere Ende) – für eine gedimmte Darstellung des Rests.
    var settledTranscript: String { voiceJoined([baseText, sessionCommitted]) }
    /// Das noch unsichere Ende der Erkennung (kann sich noch ändern).
    var volatileTranscript: String { sessionVolatile }

    var isRecording: Bool { state == .recording }

    var isBusy: Bool {
        switch state {
        case .preparing, .finishing: true
        default: false
        }
    }

    var statusText: String {
        switch state {
        case .idle:
            if let notice { return notice }
            return transcript.isEmpty
                ? "Tipp aufs Mikro und erzähl einfach drauflos."
                : "Pause – tipp aufs Mikro, um weiterzureden."
        case .preparing(let message):
            return message
        case .recording:
            return usesOnDeviceRecognition
                ? "Ich hör dir zu – alles bleibt auf deinem Gerät."
                : "Ich hör dir zu…"
        case .finishing:
            return "Ich schreib noch die letzten Worte mit…"
        case .failed(let message):
            return message
        }
    }

    var hasFailed: Bool {
        if case .failed = state { return true }
        return false
    }

    // MARK: Steuerung

    func start() async {
        switch state {
        case .idle, .failed: break
        default: return
        }
        guard elapsed < Self.maxDuration else {
            notice = "Die zehn Minuten sind voll. Übernimm den Text oder verwirf ihn."
            state = .idle
            return
        }

        let token = UUID()
        sessionID = token
        baseText = transcript
        sessionCommitted = ""
        sessionVolatile = ""
        notice = nil
        state = .preparing("Einen Moment…")

        guard await Self.requestMicrophoneAccess() else {
            if sessionID == token { state = .failed(VoiceRecorderError.microphoneDenied.message) }
            return
        }
        guard await Self.requestSpeechAccess() == .authorized else {
            if sessionID == token { state = .failed(VoiceRecorderError.speechDenied.message) }
            return
        }
        guard sessionID == token else { return }

        var createdBackend: (any VoiceTranscriptionBackend)?
        do {
            // Erst die Erkennung (ggf. Modell-Download), dann die Audio-Session – sonst bleibt andere Musik
            // während des Downloads unnötig leise.
            let backend = try await makeBackend(token: token)
            createdBackend = backend
            guard sessionID == token else {
                await backend.cancel()
                return
            }
            try activateAudioSession()
            let capture = VoiceAudioCapture()
            try capture.start(sink: backend.sink, onLevel: Self.levelForwarder(to: self, token: token))
            self.capture = capture
            self.backend = backend
            usesOnDeviceRecognition = backend.isOnDevice
            elapsedOffset = elapsed
            recordingStartedAt = .now
            state = .recording
            startTimer(token: token)
        } catch {
            if let createdBackend { await createdBackend.cancel() }
            guard sessionID == token else { return }
            deactivateAudioSession()
            state = .failed(Self.message(for: error))
        }
    }

    /// Hört auf und wartet, bis das Gesagte fertig mitgeschrieben ist.
    func stop() async {
        guard state == .recording else { return }
        let token = sessionID
        state = .finishing
        timerTask?.cancel()
        timerTask = nil
        capture?.stop()
        capture = nil
        if let backend { await backend.finish() }
        guard sessionID == token else { return }   // inzwischen verworfen
        backend = nil
        baseText = transcript
        sessionCommitted = ""
        sessionVolatile = ""
        sessionID = UUID()                            // späte Ergebnisse ignorieren
        deactivateAudioSession()
        levels = Array(repeating: 0, count: Self.barCount)
        state = .idle
    }

    /// Hinweis, wenn die App in den Hintergrund geht und die Aufnahme deshalb endet.
    func noteBackgroundStop() {
        guard state == .recording else { return }
        notice = "Pausiert, weil Kopfstimme im Hintergrund war. Tipp aufs Mikro, um weiterzureden."
    }

    /// Bricht alles ab, gibt Mikrofon und Audio-Session frei und vergisst den Text.
    func cancel() {
        sessionID = UUID()
        timerTask?.cancel()
        timerTask = nil
        capture?.stop()
        capture = nil
        if let backend {
            Task { await backend.cancel() }
        }
        backend = nil
        deactivateAudioSession()
        baseText = ""
        sessionCommitted = ""
        sessionVolatile = ""
        elapsed = 0
        elapsedOffset = 0
        notice = nil
        levels = Array(repeating: 0, count: Self.barCount)
        state = .idle
    }

    // MARK: Intern

    private func makeBackend(token: UUID) async throws -> any VoiceTranscriptionBackend {
        let onUpdate: @MainActor @Sendable (String, String) -> Void = { [weak self] committed, volatile in
            guard let self, self.sessionID == token else { return }
            self.sessionCommitted = committed
            self.sessionVolatile = volatile
        }
        do {
            let analyzer = try await AnalyzerTranscriptionBackend.make(
                locale: Self.locale,
                onStatus: { [weak self] message in
                    guard let self, self.sessionID == token else { return }
                    self.state = .preparing(message)
                },
                onUpdate: onUpdate
            )
            if let analyzer { return analyzer }
        } catch {
            // Neues Framework klappt nicht (z. B. Modell lässt sich nicht laden) → klassische Erkennung.
        }
        if let legacy = LegacyTranscriptionBackend.make(locale: Self.locale, onUpdate: onUpdate) {
            return legacy
        }
        throw VoiceRecorderError.recognizerUnavailable
    }

    private func startTimer(token: UUID) {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, self.sessionID == token, self.state == .recording else { return }
                self.elapsed = self.elapsedOffset + Date.now.timeIntervalSince(self.recordingStartedAt)
                if self.elapsed >= Self.maxDuration {
                    self.elapsed = Self.maxDuration
                    self.notice = "Zehn Minuten sind voll – ich hab aufgehört zuzuhören."
                    Task { await self.stop() }
                    return
                }
                if let backend = self.backend, backend.hasEnded {
                    // Erkennung ist von sich aus fertig: Fehler oder z. B. ~1-Minuten-Limit der Server-Erkennung.
                    self.notice = backend.endedWithError
                        ? "Die Spracherkennung ist ausgestiegen. Dein Text bis hierhin ist da – tipp aufs Mikro, um weiterzureden."
                        : "Die Spracherkennung hat eine Pause gemacht. Tipp aufs Mikro, um weiterzureden."
                    Task { await self.stop() }
                    return
                }
                if self.capture?.isRunning == false {
                    // Unterbrechung (Anruf, Mikro weg) – sauber beenden, Text bleibt.
                    self.notice = "Die Aufnahme wurde unterbrochen. Tipp aufs Mikro, um weiterzureden."
                    Task { await self.stop() }
                    return
                }
            }
        }
    }

    private func push(level: Float, token: UUID) {
        guard sessionID == token, state == .recording else { return }
        var next = levels
        next.removeFirst()
        next.append(level)
        levels = next
    }

    /// Außerhalb des MainActors gebaut, damit der Audio-Thread den Block ohne Isolationsprüfung aufrufen darf.
    nonisolated private static func levelForwarder(to recorder: VoiceRecorder, token: UUID) -> @Sendable (Float) -> Void {
        { [weak recorder] level in
            guard let target = recorder else { return }
            Task { @MainActor in
                target.push(level: level, token: token)
            }
        }
    }

    private func activateAudioSession() throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        audioSessionActive = true
        #endif
    }

    private func deactivateAudioSession() {
        #if os(iOS)
        guard audioSessionActive else { return }
        audioSessionActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    // MARK: Berechtigungen

    private static func requestMicrophoneAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        default:
            return false
        }
    }

    nonisolated private static func requestSpeechAccess() async -> SFSpeechRecognizerAuthorizationStatus {
        let current = SFSpeechRecognizer.authorizationStatus()
        guard current == .notDetermined else { return current }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }

    private static func message(for error: Error) -> String {
        if let voice = error as? VoiceRecorderError { return voice.message }
        return "Die Aufnahme klappt gerade nicht: \(error.localizedDescription)"
    }
}

/// Fehler mit freundlichen deutschen Texten.
enum VoiceRecorderError: LocalizedError {
    case microphoneDenied
    case speechDenied
    case noMicrophone
    case recognizerUnavailable

    private var settingsApp: String {
        #if os(macOS)
        return "Systemeinstellungen"
        #else
        return "Einstellungen"
        #endif
    }

    var message: String {
        switch self {
        case .microphoneDenied:
            return "Ich darf dein Mikrofon nicht benutzen. Erlaub es unter \(settingsApp) → Datenschutz & Sicherheit → Mikrofon."
        case .speechDenied:
            return "Für die Spracherkennung brauch ich dein Okay – unter \(settingsApp) → Datenschutz & Sicherheit → Spracherkennung."
        case .noMicrophone:
            return "Ich finde kein Mikrofon. Steck eins an oder prüf die Audio-Einstellungen."
        case .recognizerUnavailable:
            return "Die deutsche Spracherkennung ist gerade nicht verfügbar. Versuch's gleich noch mal – evtl. mit Internet."
        }
    }

    var errorDescription: String? { message }
}

/// Fügt Textstücke mit Leerzeichen zusammen und lässt leere weg.
func voiceJoined(_ parts: [String]) -> String {
    parts
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .joined(separator: " ")
}

// MARK: - Mikrofon

/// Greift das Mikrofon über `AVAudioEngine` ab. Der Tap läuft auf dem Audio-Thread, deshalb ist die Klasse
/// bewusst nicht MainActor-isoliert; sie wird nur vom `VoiceRecorder` (MainActor) gestartet und gestoppt.
final class VoiceAudioCapture: @unchecked Sendable {
    private let engine = AVAudioEngine()

    var isRunning: Bool { engine.isRunning }

    func start(sink: any VoiceBufferSink, onLevel: @escaping @Sendable (Float) -> Void) throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw VoiceRecorderError.noMicrophone }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            onLevel(VoiceAudioCapture.level(of: buffer))
            sink.append(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    /// RMS-Pegel des ersten Kanals, auf 0…1 gebracht (−50 dB … 0 dB).
    static func level(of buffer: AVAudioPCMBuffer) -> Float {
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return 0 }
        let samples = channels[0]
        let count = Int(buffer.frameLength)
        var sum: Float = 0
        for index in 0..<count {
            let sample = samples[index]
            sum += sample * sample
        }
        let rms = (sum / Float(count)).squareRoot()
        let decibels = 20 * log10(max(rms, 0.000_01))
        return max(0, min(1, (decibels + 50) / 50))
    }
}
