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

    /// AVSpeechUtterance rate (0...1, default 0.5). The scale is flat below the default: measured on
    /// 2026-10-28, even 0.1 only makes speech about 1.6x longer. So speed also comes from pauses.
    var rate: Float {
        switch self {
        case .slower: 0.25
        case .slow: 0.4
        case .normal: AVSpeechUtteranceDefaultSpeechRate
        }
    }

    /// Silence after each sentence, in seconds. Time to take in one idea before the next.
    var pauseAfterSentence: TimeInterval {
        switch self {
        case .slower: 1.8
        case .slow: 1.0
        case .normal: 0.3
        }
    }
}

/// On-device text-to-speech that reports when it's speaking, so the UI can offer Stop.
@MainActor
@Observable
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var isSpeaking = false
    private let synthesizer = AVSpeechSynthesizer()
    /// Sentences queued and not yet finished. Callbacks for older, cancelled ones don't match and are ignored.
    private var pending: Set<ObjectIdentifier> = []

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Speaks one sentence at a time, with a pause after each, so the speed is easy to hear.
    func speak(_ text: String, speed: ReadingSpeed) {
        stop()
        for sentence in ParaphrasePresentation.sentences(text) {
            let utterance = AVSpeechUtterance(string: sentence)
            utterance.rate = speed.rate
            utterance.postUtteranceDelay = speed.pauseAfterSentence
            pending.insert(ObjectIdentifier(utterance))
            synthesizer.speak(utterance)
        }
        isSpeaking = !pending.isEmpty
    }

    func stop() {
        pending = []
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    // Called off the main thread.
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id) }
    }

    private func finished(_ id: ObjectIdentifier) {
        guard pending.remove(id) != nil else { return }
        isSpeaking = !pending.isEmpty
    }
}
