import Foundation
@preconcurrency import AVFoundation
@preconcurrency import Speech

/// Nimmt Mikrofon-Puffer vom Audio-Thread entgegen.
protocol VoiceBufferSink: AnyObject, Sendable {
    func append(_ buffer: AVAudioPCMBuffer)
}

/// Eine Spracherkennung für eine Teilaufnahme. Liefert über `onUpdate` (sicherer Text, vorläufiger Rest).
@MainActor
protocol VoiceTranscriptionBackend: AnyObject, Sendable {
    var sink: any VoiceBufferSink { get }
    var isOnDevice: Bool { get }
    /// Die Erkennung hat von sich aus aufgehört (Fehler, Zeitlimit der Server-Erkennung) – weitere Puffer verpuffen.
    var hasEnded: Bool { get }
    /// Die Erkennung ist mit einem Fehler ausgestiegen (nicht durch `finish()`/`cancel()`).
    var endedWithError: Bool { get }
    /// Eingabe beenden und auf die letzten Ergebnisse warten.
    func finish() async
    /// Sofort abbrechen.
    func cancel() async
}

// MARK: - SpeechAnalyzer (iOS/macOS 26)

/// Neue On-Device-Erkennung mit `SpeechAnalyzer` + `SpeechTranscriber` – lädt das deutsche Modell bei Bedarf.
@MainActor
final class AnalyzerTranscriptionBackend: VoiceTranscriptionBackend {
    let isOnDevice = true
    var sink: any VoiceBufferSink { bufferSink }
    private(set) var hasEnded = false
    private(set) var endedWithError = false
    /// `finish()`/`cancel()` läuft – ein Ende der Ergebnisse ist dann gewollt.
    private var isStopping = false

    private let bufferSink: AnalyzerBufferSink
    private let analyzer: SpeechAnalyzer
    private let transcriber: SpeechTranscriber
    private let onUpdate: @MainActor @Sendable (String, String) -> Void
    private var resultsTask: Task<Void, Never>?
    private var committed = ""
    private var volatile = ""

    private init(analyzer: SpeechAnalyzer, transcriber: SpeechTranscriber, bufferSink: AnalyzerBufferSink,
                 onUpdate: @escaping @MainActor @Sendable (String, String) -> Void) {
        self.analyzer = analyzer
        self.transcriber = transcriber
        self.bufferSink = bufferSink
        self.onUpdate = onUpdate
    }

    /// `nil`, wenn Deutsch mit dem neuen Framework auf diesem Gerät nicht geht.
    static func make(locale: Locale,
                     onStatus: (String) -> Void,
                     onUpdate: @escaping @MainActor @Sendable (String, String) -> Void)
        async throws -> AnalyzerTranscriptionBackend? {
        guard let resolved = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { return nil }
        let transcriber = SpeechTranscriber(
            locale: resolved,
            transcriptionOptions: [],
            reportingOptions: [.volatileResults],
            attributeOptions: []
        )

        let wanted = resolved.identifier(.bcp47)
        let installed = await SpeechTranscriber.installedLocales
        if !installed.contains(where: { $0.identifier(.bcp47) == wanted }) {
            onStatus("Ich lade einmalig das deutsche Sprachmodell…")
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try await request.downloadAndInstall()
            }
        }

        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            return nil
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyzer.prepareToAnalyze(in: format)

        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        try await analyzer.start(inputSequence: stream)

        let backend = AnalyzerTranscriptionBackend(
            analyzer: analyzer,
            transcriber: transcriber,
            bufferSink: AnalyzerBufferSink(targetFormat: format, continuation: continuation),
            onUpdate: onUpdate
        )
        backend.listen()
        return backend
    }

    private func listen() {
        let transcriber = transcriber
        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    self?.receive(text, isFinal: result.isFinal)
                }
                self?.markEnded(failed: false)
            } catch {
                // Abbruch oder Fehler – was schon da ist, bleibt da; die Aufnahme stoppt dann mit Hinweis.
                self?.markEnded(failed: !(error is CancellationError))
            }
        }
    }

    private func markEnded(failed: Bool) {
        guard !isStopping else { return }
        hasEnded = true
        endedWithError = failed
    }

    private func receive(_ text: String, isFinal: Bool) {
        if isFinal {
            committed = voiceJoined([committed, text])
            volatile = ""
        } else {
            volatile = text
        }
        onUpdate(committed, volatile)
    }

    func finish() async {
        isStopping = true
        bufferSink.finishInput()
        do {
            try await analyzer.finalizeAndFinishThroughEndOfInput()
        } catch {
            await analyzer.cancelAndFinishNow()
        }
        if let resultsTask {
            await resultsTask.value
        }
        resultsTask = nil
        // Falls das Ende nie final wurde: vorläufigen Rest trotzdem behalten.
        if !volatile.isEmpty {
            committed = voiceJoined([committed, volatile])
            volatile = ""
            onUpdate(committed, volatile)
        }
    }

    func cancel() async {
        isStopping = true
        hasEnded = true
        bufferSink.finishInput()
        resultsTask?.cancel()
        resultsTask = nil
        await analyzer.cancelAndFinishNow()
    }
}

/// Wandelt Mikrofon-Puffer ins Analyzer-Format um und reicht sie als `AnalyzerInput` weiter.
final class AnalyzerBufferSink: VoiceBufferSink, @unchecked Sendable {
    private let lock = NSLock()
    private let targetFormat: AVAudioFormat
    private var converter: AVAudioConverter?
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?

    init(targetFormat: AVAudioFormat, continuation: AsyncStream<AnalyzerInput>.Continuation) {
        self.targetFormat = targetFormat
        self.continuation = continuation
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard let continuation, let converted = convert(buffer) else { return }
            continuation.yield(AnalyzerInput(buffer: converted))
        }
    }

    func finishInput() {
        lock.withLock {
            continuation?.finish()
            continuation = nil
        }
    }

    /// Nur unter `lock` aufrufen.
    private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if buffer.format == targetFormat { return buffer }
        if converter == nil || converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: targetFormat)
        }
        guard let converter, buffer.format.sampleRate > 0 else { return nil }

        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return nil }

        let feed = VoiceConverterFeed(buffer)
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if let next = feed.take() {
                inputStatus.pointee = .haveData
                return next
            }
            inputStatus.pointee = .noDataNow
            return nil
        }
        guard status != .error, error == nil, output.frameLength > 0 else { return nil }
        return output
    }
}

/// Gibt dem Konverter genau einmal den aktuellen Puffer (kein doppeltes Audio).
private final class VoiceConverterFeed: @unchecked Sendable {
    private var buffer: AVAudioPCMBuffer?

    init(_ buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }

    func take() -> AVAudioPCMBuffer? {
        defer { buffer = nil }
        return buffer
    }
}

// MARK: - SFSpeechRecognizer (Rückfallebene)

/// Klassische Erkennung – auf dem Gerät, wenn möglich, sonst über Apples Server.
@MainActor
final class LegacyTranscriptionBackend: VoiceTranscriptionBackend {
    let isOnDevice: Bool
    let sink: any VoiceBufferSink

    private let recognizer: SFSpeechRecognizer
    private let request: SFSpeechAudioBufferRecognitionRequest
    private let onUpdate: @MainActor @Sendable (String, String) -> Void
    private var task: SFSpeechRecognitionTask?
    private var latest = ""
    private var receivedFinal = false
    private(set) var endedWithError = false

    var hasEnded: Bool { receivedFinal }

    private init(recognizer: SFSpeechRecognizer, request: SFSpeechAudioBufferRecognitionRequest, isOnDevice: Bool,
                 onUpdate: @escaping @MainActor @Sendable (String, String) -> Void) {
        self.recognizer = recognizer
        self.request = request
        self.isOnDevice = isOnDevice
        self.onUpdate = onUpdate
        self.sink = RecognitionRequestSink(request: request)
    }

    static func make(locale: Locale,
                     onUpdate: @escaping @MainActor @Sendable (String, String) -> Void) -> LegacyTranscriptionBackend? {
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else { return nil }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        let onDevice = recognizer.supportsOnDeviceRecognition
        request.requiresOnDeviceRecognition = onDevice

        let backend = LegacyTranscriptionBackend(recognizer: recognizer, request: request,
                                                 isOnDevice: onDevice, onUpdate: onUpdate)
        backend.task = recognizer.recognitionTask(with: request, resultHandler: resultHandler(for: backend))
        return backend
    }

    /// Außerhalb des MainActors gebaut: Speech ruft den Block auf seiner eigenen Queue auf.
    nonisolated private static func resultHandler(for backend: LegacyTranscriptionBackend)
        -> @Sendable (SFSpeechRecognitionResult?, (any Error)?) -> Void {
        { [weak backend] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            guard let target = backend else { return }
            Task { @MainActor in
                target.receive(text: text, isFinal: isFinal, failed: failed)
            }
        }
    }

    private func receive(text: String?, isFinal: Bool, failed: Bool) {
        if let text { latest = text }
        if isFinal || failed {
            if failed && !receivedFinal { endedWithError = true }
            receivedFinal = true
            onUpdate(latest, "")
        } else {
            onUpdate("", latest)
        }
    }

    func finish() async {
        request.endAudio()
        var waited = 0
        while !receivedFinal && waited < 30 {
            try? await Task.sleep(for: .milliseconds(100))
            waited += 1
        }
        task?.cancel()
        task = nil
        if !receivedFinal {
            receivedFinal = true
            onUpdate(latest, "")
        }
    }

    func cancel() async {
        receivedFinal = true
        task?.cancel()
        task = nil
        request.endAudio()
    }
}

/// Reicht Puffer direkt an die Erkennungsanfrage weiter (laut Apple thread-sicher).
private final class RecognitionRequestSink: VoiceBufferSink, @unchecked Sendable {
    private let request: SFSpeechAudioBufferRecognitionRequest

    init(request: SFSpeechAudioBufferRecognitionRequest) {
        self.request = request
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        request.append(buffer)
    }
}
