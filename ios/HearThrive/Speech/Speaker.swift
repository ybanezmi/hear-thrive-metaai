import AVFoundation
import Observation
import OSLog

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
    /// What is being said, so Read aloud and each reply button only react to their own speech.
    private(set) var speakingText: String?
    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "Speaker")
    private let synthesizer = AVSpeechSynthesizer()
    /// Sentences queued and not yet finished. Callbacks for older, cancelled ones don't match and are ignored.
    private var pending: Set<ObjectIdentifier> = []
    /// Bumped by every speak and stop, so speech whose audio session is still being set up doesn't start late.
    private var generation = 0

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Where speech plays. Read aloud is for the wearer; a reply is for the other person.
    enum Output {
        /// The current Bluetooth output when there is one, so Meta glasses say it in the wearer's ear.
        case wearer
        /// The iPhone loudspeaker, even when glasses are connected, so the other person hears it.
        case outLoud
    }

    /// Whether this exact text is being said right now.
    func isSpeaking(_ text: String) -> Bool {
        isSpeaking && speakingText == text
    }

    /// Speaks one sentence at a time, with a pause after each, so the speed is easy to hear.
    /// The buttons show Stop straight away; the sentences start once the audio session is ready.
    func speak(_ text: String, speed: ReadingSpeed, output: Output = .wearer) {
        stop()
        let sentences = ParaphrasePresentation.sentences(text)
        guard !sentences.isEmpty else { return }
        let current = generation
        isSpeaking = true
        speakingText = text
        Task {
            await AudioSessionQueue.configure(for: output)
            // Stopped, or something else started, while the session was being set up.
            guard current == generation else { return }
            for sentence in sentences {
                let utterance = AVSpeechUtterance(string: sentence)
                utterance.rate = speed.rate
                utterance.postUtteranceDelay = speed.pauseAfterSentence
                pending.insert(ObjectIdentifier(utterance))
                synthesizer.speak(utterance)
            }
        }
    }

    func stop() {
        generation += 1
        pending = []
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
        speakingText = nil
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
        if !isSpeaking { speakingText = nil }
        // Finished reading on its own: let other audio come back up. Not in stop(), which also runs
        // while listening, when the session must stay active for the mic.
        if pending.isEmpty {
            AudioSessionQueue.deactivate()
        }
    }
}

/// Changing and activating the shared audio session can block, so it never happens on the main thread.
/// One serial queue keeps activate and deactivate in order. Holds no actor state.
private enum AudioSessionQueue {
    private static let queue = DispatchQueue(label: "com.ginjikoibito.hearthrive.audio-session")
    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "Speaker")

    /// Spoken-audio playback goes to the current Bluetooth output, so Meta glasses speakers say it privately
    /// in the wearer's ear. Listening sets its own record session when it starts.
    static func configure(for output: Speaker.Output) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async {
                do {
                    let session = AVAudioSession.sharedInstance()
                    switch output {
                    case .wearer:
                        try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
                    case .outLoud:
                        // Play-and-record without Bluetooth options keeps audio on the iPhone; defaultToSpeaker
                        // picks the loudspeaker over the earpiece. Nothing is recorded.
                        try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .duckOthers])
                    }
                    try session.setActive(true)
                } catch {
                    log.error("Speech output session failed: \(String(describing: error), privacy: .public)")
                }
                done.resume()
            }
        }
    }

    /// Lets other audio come back up after reading finished on its own.
    static func deactivate() {
        queue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
