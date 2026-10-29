import AVFoundation
import OSLog

/// Changing and activating the shared audio session can block, so it never happens on the main thread.
/// One serial queue keeps activate and deactivate in order. Holds no actor state.
enum AudioSessionQueue {
    private static let queue = DispatchQueue(label: "com.ginjikoibito.hearthrive.audio-session")
    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "AudioSession")

    /// Listening: record and play. Bluetooth HFP lets the Meta glasses mic act as input later.
    /// Shared by LiveTranscriber and RemoteTranscriber.
    static func activateForListening() async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            queue.async {
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
                    try session.setActive(true, options: .notifyOthersOnDeactivation)
                    done.resume()
                } catch {
                    done.resume(throwing: error)
                }
            }
        }
    }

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

    /// Lets other audio come back up after reading or listening ends.
    static func deactivate() {
        queue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
