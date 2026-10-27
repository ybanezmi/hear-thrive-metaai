import AVFoundation
import Observation

@MainActor
@Observable
final class ListenModel {
    enum Paraphrase: Equatable {
        case none
        case loading
        case simplified(Simplification)
        /// Couldn't simplify safely; the UI shows the verbatim transcript only.
        case unavailable(String)
    }

    // Live STT is on-device (SpeechAnalyzer). TODO: Muse Voice Transcribe via the Worker's /stt, keeping this as fallback.
    var transcript = ""
    var paraphrase: Paraphrase = .none
    let transcriber = LiveTranscriber()
    /// Slower than default: easier to follow for people with aphasia.
    private let speechRate: Float = AVSpeechUtteranceDefaultSpeechRate * 0.8

    private let client: BackendClient?
    private let synthesizer = AVSpeechSynthesizer()
    private var buffer: TranscriptBuffer?
    private var simplifyTask: Task<Void, Never>?

    var isListening: Bool { transcriber.state == .listening }

    func toggleListening() async {
        switch transcriber.state {
        case .listening: await stopListening()
        case .idle, .failed: await startListening()
        case .preparing: break
        }
    }

    func startListening() async {
        synthesizer.stopSpeaking(at: .immediate)
        paraphrase = .none
        buffer = TranscriptBuffer(base: transcript)
        transcriber.onResult = { [weak self] text, isFinal in
            guard let self, var buffer = self.buffer else { return }
            buffer.update(text: text, isFinal: isFinal)
            self.buffer = buffer
            self.transcript = buffer.text
        }
        await transcriber.start()
    }

    func stopListening() async {
        await transcriber.stop()
        if var buffer {
            buffer.finish()
            transcript = buffer.text
        }
        buffer = nil
    }

    init(client: BackendClient? = try? .fromInfoPlist()) {
        self.client = client
        #if DEBUG
        // UI work without a backend: launch with `-uiSample` to show a synthetic, already-validated example.
        if ProcessInfo.processInfo.arguments.contains("-uiSample") {
            transcript = "Your appointment with Dr. Santos is on Tuesday at 3:30. Don't eat anything after 8 the night before."
            paraphrase = .simplified(Simplification(
                simplified: "See Dr. Santos on Tuesday at 3:30. Do not eat after 8 the night before.",
                keyPoints: ["No food after 8"],
                preservedTerms: ["Dr. Santos", "Tuesday", "3:30"]
            ))
        }
        #endif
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

    private func simplify() async {
        if isListening { await stopListening() }
        let source = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !Task.isCancelled, !source.isEmpty else { return }
        guard let client else {
            paraphrase = .unavailable("Simpler words aren't set up yet. The exact words are still here.")
            return
        }
        paraphrase = .loading
        let response: SimplifyResponse
        do {
            response = try await client.simplify(transcript: source)
        } catch {
            if !Task.isCancelled {
                paraphrase = .unavailable("No connection right now. The exact words are still here.")
            }
            return
        }
        guard !Task.isCancelled else { return }
        switch response {
        case .ok(let result) where SimplificationValidator.problems(source: source, output: result).isEmpty:
            paraphrase = .simplified(result)
        case .ok, .unsafe:
            paraphrase = .unavailable("Let's keep the exact words for this one. They are above.")
        }
    }

    func speak(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = speechRate
        synthesizer.speak(utterance)
    }
}
