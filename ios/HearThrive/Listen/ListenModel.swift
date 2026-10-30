import AVFoundation
import Foundation
import Observation
import os

@MainActor
@Observable
final class ListenModel {
    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "Listen")

    enum Paraphrase: Equatable {
        case none
        case loading
        case simplified(Simplification, source: SimplificationSource)
        /// Couldn't simplify safely; the UI shows the verbatim transcript only.
        case unavailable(String)
    }

    /// Who is turning speech into text right now. Shown under the listening card.
    enum ListeningEngine: Equatable {
        case museVoiceTranscribe, onDevice

        var label: String {
            switch self {
            case .museVoiceTranscribe: "Speech to text by Meta Muse Voice Transcribe"
            case .onDevice: "Speech to text on this iPhone"
            }
        }
    }

    var transcript = ""
    var paraphrase: Paraphrase = .none
    private(set) var engine: ListeningEngine = .onDevice
    let speaker = Speaker()

    private let client: BackendClient?
    /// Muse Voice Transcribe through the Worker. Nil when no backend is configured.
    private let remote: RemoteTranscriber?
    /// Apple SpeechAnalyzer: used in Offline mode, and whenever Muse Voice Transcribe can't be reached.
    private let onDevice: LiveTranscriber
    private var buffer: TranscriptBuffer?
    private var simplifyTask: Task<Void, Never>?

    var listeningState: LiveTranscriber.State {
        switch engine {
        case .museVoiceTranscribe: remote?.state ?? .idle
        case .onDevice: onDevice.state
        }
    }

    var level: Float {
        switch engine {
        case .museVoiceTranscribe: remote?.level ?? 0
        case .onDevice: onDevice.level
        }
    }

    var isListening: Bool { listeningState == .listening }

    init(client: BackendClient? = try? .fromInfoPlist()) {
        self.client = client
        // One audio engine for both, so the mic input is only ever set up once.
        let engine = AVAudioEngine()
        onDevice = LiveTranscriber(engine: engine)
        remote = client.map { RemoteTranscriber(client: $0, engine: engine) }
        onDevice.onResult = { [weak self] text, isFinal in self?.receive(text, isFinal: isFinal) }
        remote?.onResult = { [weak self] text, isFinal in self?.receive(text, isFinal: isFinal) }
        remote?.onFailure = { [weak self] _ in
            // Mid-session problem (connection lost, daily budget used up): keep listening on this iPhone.
            Task { [weak self] in await self?.listenOnDevice() }
        }
        #if DEBUG
        // UI work without a backend: launch with `-uiSample` to show a synthetic, already-validated example.
        if ProcessInfo.processInfo.arguments.contains("-uiSample") {
            transcript = "Your appointment with Dr. Santos is on Tuesday at 3:30. Don't eat anything after 8 the night before."
            paraphrase = .simplified(Simplification(
                simplified: "See Dr. Santos on Tuesday at 3:30. Do not eat after 8 the night before.",
                keyPoints: ["No food after 8"],
                preservedTerms: ["Dr. Santos", "Tuesday", "3:30"],
                suggestedReplies: ["I will be there", "Can we change the day?", "Thank you for telling me"]
            ), source: .museSpark)
        }
        #endif
    }

    func toggleListening() async {
        switch listeningState {
        case .listening: await stopListening()
        case .idle, .failed: await startListening()
        case .preparing, .finishing: break
        }
    }

    func startListening() async {
        speaker.stop()
        paraphrase = .none
        buffer = TranscriptBuffer(base: transcript)
        if !AppSettings.offlineMode, let remote {
            engine = .museVoiceTranscribe
            if await remote.start() { return }
            // The Worker or Meta is out of reach: listen on this iPhone instead.
        }
        await listenOnDevice()
    }

    func stopListening() async {
        switch engine {
        case .museVoiceTranscribe: await remote?.stop()
        case .onDevice: await onDevice.stop()
        }
        if var buffer {
            buffer.finish(keepingPartial: engine == .museVoiceTranscribe)
            transcript = buffer.text
        }
        buffer = nil
    }

    private func listenOnDevice() async {
        guard buffer != nil else { return }
        engine = .onDevice
        await onDevice.start()
    }

    private func receive(_ text: String, isFinal: Bool) {
        guard var buffer else { return }
        buffer.update(text: text, isFinal: isFinal)
        self.buffer = buffer
        transcript = buffer.text
    }

    /// Returns the task so tests can wait for it; the UI ignores it.
    @discardableResult
    func startSimplifying() -> Task<Void, Never> {
        simplifyTask?.cancel()
        let task = Task { await simplify() }
        simplifyTask = task
        return task
    }

    /// The user changed their mind: drop the request and show the button again.
    func stopSimplifying() {
        simplifyTask?.cancel()
        simplifyTask = nil
        if paraphrase == .loading { paraphrase = .none }
    }

    /// Ready for the next conversation: clears the exact words and the result.
    /// "Read text aloud": the words from a photo become the exact words, so they can be edited,
    /// simplified again or read aloud like anything that was said.
    func showRead(_ outcome: ReadOutcome, source: SimplificationSource) async {
        if isListening { await stopListening() }
        stopSimplifying()
        speaker.stop()
        switch outcome {
        case .read(let result):
            transcript = result.seenText
            paraphrase = .simplified(result.simplification, source: source)
        case .copiedOnly(let text):
            transcript = text
            paraphrase = .unavailable(ListenMessages.keepExactWords)
        case .noText:
            break
        }
    }

    func startOver() {
        stopSimplifying()
        speaker.stop()
        // While listening, keep listening but forget what was already heard.
        if buffer != nil { buffer = TranscriptBuffer(base: "") }
        transcript = ""
        paraphrase = .none
    }

    private func simplify() async {
        if isListening { await stopListening() }
        let source = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !Task.isCancelled, !source.isEmpty else { return }

        paraphrase = .loading
        if AppSettings.offlineMode {
            await show(simplifyOnDevice(source, otherwise: ListenMessages.onDeviceUnavailable))
            return
        }
        guard let client else {
            await show(simplifyOnDevice(source, otherwise: ListenMessages.notSetUp))
            return
        }
        let response: SimplifyResponse
        do {
            response = try await client.simplify(transcript: source, replyLanguage: AppSettings.replyLanguage)
        } catch {
            guard !Task.isCancelled else { return }
            // Muse Spark is out of reach or paused: use the on-device model if this iPhone has one.
            await show(simplifyOnDevice(source, otherwise: ListenMessages.message(for: error)))
            return
        }
        guard !Task.isCancelled else { return }
        // Muse Spark's answer failed the meaning checks. Don't ask another model: keep the exact words.
        // Problems contain transcript words, so only the check names are logged.
        switch response {
        case .ok(let result):
            let problems = SimplificationValidator.problems(source: source, output: result)
            if problems.isEmpty {
                paraphrase = .simplified(result, source: .museSpark)
                return
            }
            Self.log.info("app checks failed: \(SimplificationValidator.failedChecks(problems), privacy: .public)")
        case .unsafe(let reasons):
            Self.log.info("worker checks failed: \(SimplificationValidator.failedChecks(reasons), privacy: .public)")
        }
        paraphrase = .unavailable(ListenMessages.keepExactWords)
    }

    /// Shows a result unless the user stopped simplifying meanwhile.
    private func show(_ result: Paraphrase) {
        guard !Task.isCancelled else { return }
        paraphrase = result
    }

    private func simplifyOnDevice(_ source: String, otherwise message: String) async -> Paraphrase {
        guard OnDeviceSimplifier.isAvailable else { return .unavailable(message) }
        do {
            let result = try await OnDeviceSimplifier().simplify(source)
            return SimplificationValidator.problems(source: source, output: result).isEmpty
                ? .simplified(result, source: .onDevice)
                : .unavailable(ListenMessages.keepExactWords)
        } catch {
            return .unavailable(message)
        }
    }
}

/// What to say when simpler words aren't available. Short, calm, and says what happens next.
enum ListenMessages {
    static let keepExactWords = "Let's keep the exact words for this one. They are above."
    static let notSetUp = "Simpler words aren't set up yet. The exact words are still here."
    static let onDeviceUnavailable = "Offline simpler words need Apple Intelligence on this iPhone. The exact words are still here."

    static func message(for error: Error) -> String {
        switch error as? BackendClient.ClientError {
        case .rateLimited: "Simpler words need a short break. Try again in a minute."
        case .budgetReached: "Simpler words are paused until tomorrow. The exact words are still here."
        default: "No connection right now. The exact words are still here."
        }
    }
}
