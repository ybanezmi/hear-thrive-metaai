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

    /// Kokoro's speed multiplier (1 is its natural pace).
    var voiceSpeed: Float {
        switch self {
        case .slower: 0.7
        case .slow: 0.85
        case .normal: 1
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

/// Whose voice reads aloud. Some people follow one voice more easily than another.
enum SpeechVoice: String, CaseIterable, Identifiable {
    case female, male

    var id: Self { self }

    var title: String {
        switch self {
        case .female: "Female"
        case .male: "Male"
        }
    }

    /// The Kokoro voice style in `voices.npz`, American English.
    var kokoroName: String {
        switch self {
        case .female: "af_heart"
        case .male: "am_michael"
        }
    }

    var systemGender: AVSpeechSynthesisVoiceGender {
        switch self {
        case .female: .female
        case .male: .male
        }
    }

    /// The best installed English system voice of this gender, for when Kokoro can't speak.
    /// nil leaves the choice to iOS.
    var systemVoice: AVSpeechSynthesisVoice? {
        let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") && $0.gender == systemGender }
        let ranked = english.sorted {
            ($0.language == "en-US" ? 1 : 0, $0.quality.rawValue) > ($1.language == "en-US" ? 1 : 0, $1.quality.rawValue)
        }
        return ranked.first
    }
}

/// On-device text-to-speech that reports when it's speaking, so the UI can offer Stop. Speaks with Kokoro,
/// or the system voice when Kokoro can't, so speech never goes silent.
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
    private let voice = KokoroVoice.shared
    private var audioEngine: AVAudioEngine?
    private var player: AVAudioPlayerNode?

    override init() {
        super.init()
        synthesizer.delegate = self
        voice.prepare()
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
        let chosen = AppSettings.speechVoice
        let natural = AppSettings.naturalVoice
        isSpeaking = true
        speakingText = text
        Task {
            await AudioSessionQueue.configure(for: output)
            // Stopped, or something else started, while the session was being set up.
            guard current == generation else { return }
            guard natural else {
                speakWithSystemVoice(sentences, speed: speed, voice: chosen)
                return
            }
            await play(sentences, speed: speed, voice: chosen, generation: current)
        }
    }

    /// Kokoro, one sentence at a time. If it can't say a sentence, the system voice says the rest.
    private func play(_ sentences: [String], speed: ReadingSpeed, voice chosen: SpeechVoice, generation current: Int) async {
        for (index, sentence) in sentences.enumerated() {
            let samples = await voice.samples(for: sentence, speed: speed.voiceSpeed, voice: chosen)
            guard current == generation else { return }
            guard let samples, startPlayer(), let buffer = Self.buffer(samples) else {
                speakWithSystemVoice(Array(sentences[index...]), speed: speed, voice: chosen)
                return
            }
            await playToEnd(buffer)
            guard current == generation else { return }
            if index < sentences.count - 1 {
                try? await Task.sleep(for: .seconds(speed.pauseAfterSentence))
                guard current == generation else { return }
            }
        }
        stopPlayer()
        isSpeaking = false
        speakingText = nil
        AudioSessionQueue.deactivate()
    }

    private func speakWithSystemVoice(_ sentences: [String], speed: ReadingSpeed, voice chosen: SpeechVoice) {
        let systemVoice = chosen.systemVoice
        for sentence in sentences {
            let utterance = AVSpeechUtterance(string: sentence)
            utterance.voice = systemVoice
            utterance.rate = speed.rate
            utterance.postUtteranceDelay = speed.pauseAfterSentence
            pending.insert(ObjectIdentifier(utterance))
            synthesizer.speak(utterance)
        }
    }

    /// One engine per speak, because the audio session may have changed since the last one.
    private func startPlayer() -> Bool {
        if audioEngine != nil { return true }
        guard let format = Self.format else { return false }
        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        do {
            try engine.start()
        } catch {
            Self.log.error("audio engine failed: \(String(describing: error), privacy: .public)")
            return false
        }
        node.play()
        audioEngine = engine
        player = node
        return true
    }

    private func stopPlayer() {
        player?.stop()
        audioEngine?.stop()
        player = nil
        audioEngine = nil
    }

    /// Returns when the audio has played, or straight away once stopped.
    private func playToEnd(_ buffer: AVAudioPCMBuffer) async {
        guard let player else { return }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in
                done.resume()
            }
        }
    }

    private static let format = AVAudioFormat(standardFormatWithSampleRate: KokoroVoice.sampleRate, channels: 1)

    private static func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard
            let format,
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
            let channel = buffer.floatChannelData?[0]
        else { return nil }
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBufferPointer { source in
            if let base = source.baseAddress { channel.update(from: base, count: source.count) }
        }
        return buffer
    }

    func stop() {
        generation += 1
        pending = []
        synthesizer.stopSpeaking(at: .immediate)
        stopPlayer()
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
