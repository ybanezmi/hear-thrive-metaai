import AVFoundation
import Observation

@MainActor
@Observable
final class UnderstandModel {
    enum Paraphrase: Equatable {
        case none
        case loading
        case simplified(Simplification)
        /// Couldn't simplify safely; the UI shows the verbatim transcript only.
        case unavailable(String)
    }

    // TODO: replace manual entry with live STT (Muse Voice Transcribe via the Worker's /stt).
    var transcript = ""
    var paraphrase: Paraphrase = .none
    var speechRate: Float = AVSpeechUtteranceDefaultSpeechRate * 0.8

    private let client: BackendClient?
    private let synthesizer = AVSpeechSynthesizer()

    init(client: BackendClient? = try? .fromInfoPlist()) {
        self.client = client
    }

    func simplify() async {
        let source = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return }
        guard let client else {
            paraphrase = .unavailable("App isn't configured to reach the server.")
            return
        }
        paraphrase = .loading
        do {
            switch try await client.simplify(transcript: source) {
            case .ok(let result) where SimplificationValidator.problems(source: source, output: result).isEmpty:
                paraphrase = .simplified(result)
            case .ok, .unsafe:
                paraphrase = .unavailable("Couldn't simplify this safely. Showing exactly what was said.")
            }
        } catch {
            paraphrase = .unavailable("Couldn't reach the server. Showing exactly what was said.")
        }
    }

    func speak(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = speechRate
        synthesizer.speak(utterance)
    }
}
