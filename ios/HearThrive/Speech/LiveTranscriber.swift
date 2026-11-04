import AVFoundation
import OSLog
import Speech

/// Live, on-device transcription with SpeechAnalyzer. Audio is processed in memory and never stored.
@MainActor
@Observable
final class LiveTranscriber {
    enum State: Equatable {
        case idle, preparing, listening
        /// The mic is off; the last words are still being turned into text.
        case finishing
        case failed(String)
    }

    private(set) var state: State = .idle
    /// Microphone level, 0...1, for the waveform.
    private(set) var level: Float = 0
    /// Each partial (volatile) or final result: (text, isFinal).
    var onResult: ((String, Bool) -> Void)?

    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "LiveTranscriber")
    /// Shared with RemoteTranscriber: one engine owns the mic input, so the two never fight over it.
    private let engine: AVAudioEngine
    private var analyzer: SpeechAnalyzer?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?

    init(engine: AVAudioEngine) {
        self.engine = engine
    }

    func start() async {
        switch state {
        case .idle, .failed: break
        case .preparing, .listening, .finishing: return
        }
        state = .preparing
        do {
            try await Self.requestPermissions()
            // SpeechTranscriber is the newer model; DictationTranscriber covers devices and simulators without it.
            let fallback = Locale(identifier: "en-US")
            let module: any SpeechModule
            if SpeechTranscriber.isAvailable {
                let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current) ?? fallback
                let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
                resultsTask = forward(transcriber.results) { $0.text }
                module = transcriber
            } else {
                let locale = await DictationTranscriber.supportedLocale(equivalentTo: .current) ?? fallback
                let transcriber = DictationTranscriber(locale: locale, preset: .progressiveLongDictation)
                resultsTask = forward(transcriber.results) { $0.text }
                module = transcriber
            }
            Self.log.info("Using \(String(describing: type(of: module)), privacy: .public)")

            if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                try await request.downloadAndInstall()
            }
            guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
                throw TranscriberError.unavailable
            }

            let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
            inputContinuation = continuation
            let analyzer = SpeechAnalyzer(modules: [module])
            self.analyzer = analyzer

            try await AudioSessionQueue.activateForListening()
            let micFormat = try Self.micFormat(of: engine.inputNode)
            Self.logInput(micFormat, log: Self.log)
            let pipe = try AudioPipe(
                from: micFormat,
                to: analyzerFormat,
                continuation: continuation,
                onLevel: { @Sendable [weak self] level in
                    Task { @MainActor in self?.level = level }
                }
            )
            Self.installTap(on: engine.inputNode, format: micFormat, pipe: pipe)
            engine.prepare()
            try engine.start()
            try await analyzer.start(inputSequence: stream)
            state = .listening
        } catch {
            Self.log.error("Live transcription failed to start: \(String(describing: error), privacy: .public)")
            await teardown(finalize: false)
            state = .failed(Self.message(for: error))
        }
    }

    func stop() async {
        guard state == .listening || state == .preparing else { return }
        state = .finishing
        await teardown(finalize: true)
        state = .idle
    }

    private func teardown(finalize: Bool) async {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        inputContinuation?.finish()
        inputContinuation = nil
        if finalize {
            // Flush the last words, then let the results stream end on its own.
            try? await analyzer?.finalizeAndFinishThroughEndOfInput()
            await resultsTask?.value
        } else {
            await analyzer?.cancelAndFinishNow()
            resultsTask?.cancel()
        }
        analyzer = nil
        resultsTask = nil
        level = 0
        AudioSessionQueue.deactivate()
    }

    /// Forwards a module's results to `onResult` until the stream ends.
    private func forward<Results: AsyncSequence & Sendable>(
        _ results: Results,
        text: @escaping (Results.Element) -> AttributedString
    ) -> Task<Void, Never> where Results.Element: SpeechModuleResult {
        Task { [weak self] in
            do {
                for try await result in results {
                    self?.onResult?(String(text(result).characters), result.isFinal)
                }
            } catch {
                // The stream ends with an error only when analysis is cancelled; nothing to show.
            }
        }
    }

    // MARK: - Nonisolated helpers (their closures run on audio and system threads)

    private nonisolated static func installTap(on input: AVAudioInputNode, format: AVAudioFormat, pipe: AudioPipe) {
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            pipe.process(buffer)
        }
    }

    private nonisolated static func requestPermissions() async throws {
        guard await AVAudioApplication.requestRecordPermission() else { throw TranscriberError.microphoneDenied }
        let status = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard status == .authorized else { throw TranscriberError.speechDenied }
    }

    /// The mic's current hardware format. After speech playback changes the audio session, the input node's
    /// output format can be out of date, and a tap in that format makes AVAudioEngine abort the app.
    /// Shared with RemoteTranscriber.
    nonisolated static func micFormat(of input: AVAudioInputNode) throws -> AVAudioFormat {
        let format = input.inputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw TranscriberError.micNotReady }
        return format
    }

    /// Logs the mic format and route (no audio), e.g. to spot an 8 kHz Bluetooth mic. Shared with RemoteTranscriber.
    nonisolated static func logInput(_ format: AVAudioFormat, log: Logger) {
        let route = AVAudioSession.sharedInstance().currentRoute.inputs.map(\.portType.rawValue).joined(separator: ",")
        log.info("Mic input \(format.sampleRate, privacy: .public) Hz, \(format.channelCount, privacy: .public) ch, route \(route, privacy: .public)")
    }

    private static func message(for error: Error) -> String {
        switch error as? TranscriberError {
        case .microphoneDenied: "The microphone is turned off. You can turn it on in Settings."
        case .speechDenied: "Speech to text is turned off. You can turn it on in Settings."
        case .unavailable, .transcriberUnavailable: "Listening doesn't work on this device. You can type instead."
        case .micNotReady: "The microphone isn't ready. Try again."
        case nil: "Listening didn't start."
        }
    }
}

enum TranscriberError: Error {
    case microphoneDenied, speechDenied, unavailable
    /// SpeechTranscriber reports no on-device support (e.g. some simulators).
    case transcriberUnavailable
    /// The mic reports no usable format, for example during a route change.
    case micNotReady
}

/// Converts microphone buffers to the analyzer's format and reports the input level.
/// Runs on the audio render thread, so it holds no actor-isolated state.
private final class AudioPipe: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let outputFormat: AVAudioFormat
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let onLevel: @Sendable (Float) -> Void

    init(
        from inputFormat: AVAudioFormat,
        to outputFormat: AVAudioFormat,
        continuation: AsyncStream<AnalyzerInput>.Continuation,
        onLevel: @escaping @Sendable (Float) -> Void
    ) throws {
        guard let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
            throw TranscriberError.unavailable
        }
        self.converter = converter
        self.outputFormat = outputFormat
        self.continuation = continuation
        self.onLevel = onLevel
    }

    func process(_ buffer: AVAudioPCMBuffer) {
        onLevel(AudioLevel.normalized(rms: AudioLevel.rms(buffer)))

        let ratio = outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 1
        guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }

        if converter.convertOnce(buffer, into: output) {
            continuation.yield(AnalyzerInput(buffer: output))
        }
    }
}

extension AVAudioConverter {
    /// Converts one whole mic buffer; returns false if nothing came out. Shared with RemoteTranscriber.
    /// The input block runs synchronously inside convert(to:error:), so its captures never cross threads,
    /// even though the SDK marks the block @Sendable.
    func convertOnce(_ buffer: AVAudioPCMBuffer, into output: AVAudioPCMBuffer) -> Bool {
        nonisolated(unsafe) let input = buffer
        nonisolated(unsafe) var consumed = false
        var error: NSError?
        convert(to: output, error: &error) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return input
        }
        return error == nil && output.frameLength > 0
    }
}

extension AudioLevel {
    /// RMS amplitude of a float mic buffer (first channel).
    static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let count = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<count { sum += samples[i] * samples[i] }
        return (sum / Float(count)).squareRoot()
    }
}
