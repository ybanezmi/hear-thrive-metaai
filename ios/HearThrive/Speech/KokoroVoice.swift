import Foundation
import OSLog
import UIKit
#if !targetEnvironment(simulator)
import KokoroSwift
import MLX
import MLXUtilsLibrary
#endif

/// Kokoro-82M, on this iPhone. Turns one sentence into audio samples; nothing leaves the device.
/// The model is slow to load and to run, so everything happens on one serial queue. Holds no actor state.
/// MLX has no simulator support, so there `samples` is always nil and `Speaker` uses the system voice.
final class KokoroVoice: @unchecked Sendable {
    static let shared = KokoroVoice()
    static let sampleRate = 24_000.0

    private let queue = DispatchQueue(label: "com.ginjikoibito.hearthrive.kokoro", qos: .userInitiated)
    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "KokoroVoice")
    #if !targetEnvironment(simulator)
    private var engine: KokoroTTS?
    /// Every voice style in `voices.npz`, keyed like "af_heart.npy". Small, so all are kept.
    private var styles: [String: MLXArray] = [:]
    private var didLoad = false
    /// iOS ends an app that uses the GPU in the background, so no work starts while it's there.
    private var isInBackground = false
    private var observers: [any NSObjectProtocol] = []
    /// Size of the bundled model. The package force-unwraps while loading, so a bad file must not reach it.
    private static let modelBytes = 327_115_152
    private static let gpuCacheBytes = 64 * 1024 * 1024

    private init() {
        let center = NotificationCenter.default
        observers = [
            // Waits for any sentence in progress, so the GPU is idle before the app is in the background.
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [self] _ in
                queue.sync { isInBackground = true }
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [self] _ in
                queue.async { self.isInBackground = false }
            },
        ]
    }
    #endif

    /// Loads the model ahead of time, so the first sentence doesn't wait for it.
    func prepare() {
        #if !targetEnvironment(simulator)
        queue.async { self.loadIfNeeded() }
        #endif
    }

    /// The sentence as mono audio at `sampleRate`, or nil if Kokoro can't say it.
    func samples(for sentence: String, speed: Float, voice: SpeechVoice) async -> [Float]? {
        #if targetEnvironment(simulator)
        return nil
        #else
        await withCheckedContinuation { done in
            queue.async {
                done.resume(returning: self.generate(sentence, speed: speed, voice: voice))
            }
        }
        #endif
    }

    #if !targetEnvironment(simulator)
    private func loadIfNeeded() {
        guard !didLoad, !isInBackground else { return }
        didLoad = true
        guard
            let model = Bundle.main.url(forResource: "kokoro-v1_0", withExtension: "safetensors"),
            let voices = Bundle.main.url(forResource: "voices", withExtension: "npz")
        else {
            Self.log.error("model files missing")
            return
        }
        // Failures here leave the system voice in charge, instead of crashing inside the package.
        let size = (try? model.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        guard size == Self.modelBytes, (try? MLX.loadArrays(url: model)) != nil else {
            Self.log.error("model file unreadable")
            return
        }
        guard let all = NpyzReader.read(fileFromPath: voices), SpeechVoice.allCases.allSatisfy({ all["\($0.kokoroName).npy"] != nil }) else {
            Self.log.error("voice missing")
            return
        }
        GPU.set(cacheLimit: Self.gpuCacheBytes)
        styles = all
        engine = KokoroTTS(modelPath: model)
    }

    private func generate(_ sentence: String, speed: Float, voice: SpeechVoice) -> [Float]? {
        guard !isInBackground else { return nil }
        loadIfNeeded()
        guard let engine, let style = styles["\(voice.kokoroName).npy"] else { return nil }
        do {
            return try engine.generateAudio(voice: style, language: .enUS, text: sentence, speed: speed).0
        } catch {
            Self.log.error("generation failed: \(String(describing: type(of: error)), privacy: .public)")
            return nil
        }
    }
    #endif
}
