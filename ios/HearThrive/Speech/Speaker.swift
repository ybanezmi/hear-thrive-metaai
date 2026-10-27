import AVFoundation
import Observation

/// How fast "Read aloud" speaks. Slower than default is easier to follow for people with aphasia.
enum ReadingSpeed: String, CaseIterable, Identifiable {
    case slower, slow, normal

    var id: Self { self }

    var title: String {
        switch self {
        case .slower: "Slower"
        case .slow: "Slow"
        case .normal: "Normal"
        }
    }

    /// Multiplier on the system's default speech rate.
    var multiplier: Float {
        switch self {
        case .slower: 0.6
        case .slow: 0.8
        case .normal: 1.0
        }
    }
}

/// On-device text-to-speech that reports when it's speaking, so the UI can offer Stop.
@MainActor
@Observable
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var isSpeaking = false
    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, speed: ReadingSpeed) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * speed.multiplier
        synthesizer.speak(utterance)
        isSpeaking = true
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    // Called off the main thread. Re-reading the synthesizer keeps a stopped utterance
    // from hiding Stop while a new one is already speaking.
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = self.synthesizer.isSpeaking }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = self.synthesizer.isSpeaking }
    }
}
