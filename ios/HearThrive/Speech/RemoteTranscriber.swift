import AVFoundation
import Foundation
import OSLog

/// Live transcription with Meta Muse Voice Transcribe through the Worker's /stt WebSocket.
/// Mic audio is converted to 16 kHz 16-bit mono PCM in memory and streamed. It is never stored.
@MainActor
@Observable
final class RemoteTranscriber {
    private(set) var state: LiveTranscriber.State = .idle
    /// Microphone level, 0...1, for the waveform.
    private(set) var level: Float = 0
    /// Each partial or final result: (text, isFinal).
    var onResult: ((String, Bool) -> Void)?
    /// A running session ended with an error, so the caller can switch to on-device listening.
    var onFailure: ((RemoteTranscriptFailure) -> Void)?

    private static let log = Logger(subsystem: "com.ybanezmi.hearthrive", category: "RemoteTranscriber")
    private static let readyTimeout: Duration = .seconds(5)
    /// After "end" the Worker waits up to 5 s for Meta to finish the last turn, then closes the session.
    /// This is the most we wait for the last words, a little longer so the Worker's close arrives first.
    private static let finishTimeout: Duration = .seconds(7)

    private let client: BackendClient
    /// Shared with LiveTranscriber, so only one engine ever uses the mic input.
    private let engine: AVAudioEngine
    private var socket: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    /// Turns already finalized. The Worker can report a turn's final text more than once.
    private var finalizedTurns: Set<String> = []

    init(client: BackendClient, engine: AVAudioEngine) {
        self.client = client
        self.engine = engine
    }

    /// Starts streaming. Returns false only when the Worker or Meta is out of reach, so the caller can
    /// listen on-device instead. Other problems (like a denied microphone) end in `.failed`.
    func start() async -> Bool {
        switch state {
        case .idle, .failed: break
        case .preparing, .listening, .finishing: return true
        }
        state = .preparing
        finalizedTurns = []

        guard await AVAudioApplication.requestRecordPermission() else {
            state = .failed("The microphone is turned off. You can turn it on in Settings.")
            return true
        }
        guard let request = client.sttRequest() else {
            state = .idle
            return false
        }
        let socket = client.session.webSocketTask(with: request)
        socket.resume()
        guard await Self.waitForReady(socket, timeout: Self.readyTimeout) else {
            Self.log.info("Voice Transcribe not reachable; falling back")
            socket.cancel(with: .goingAway, reason: nil)
            state = .idle
            return false
        }
        // Stopped while we waited for the Worker: don't turn the mic on after all.
        guard state == .preparing else {
            socket.cancel(with: .normalClosure, reason: nil)
            return true
        }
        self.socket = socket
        receiveTask = receive(from: socket)

        do {
            try LiveTranscriber.configureSession()
            let input = engine.inputNode
            LiveTranscriber.logInput(input.outputFormat(forBus: 0), log: Self.log)
            let sender = try PCMSender(
                from: input.outputFormat(forBus: 0),
                socket: socket,
                onLevel: { @Sendable [weak self] level in
                    Task { @MainActor in self?.level = level }
                }
            )
            Self.installTap(on: input, sender: sender)
            engine.prepare()
            try engine.start()
            state = .listening
        } catch {
            Self.log.error("Remote listening failed to start: \(String(describing: error), privacy: .public)")
            await teardown()
            state = .failed("Listening didn't start.")
        }
        return true
    }

    /// Stops the mic, then waits briefly for the last words before closing the session.
    func stop() async {
        guard state == .listening || state == .preparing else { return }
        state = .finishing
        stopMic()
        // Tell the Worker the speaker finished; it closes the session once the last turn is done.
        try? await socket?.send(.string(#"{"type":"end"}"#))
        let socket = socket
        let timeout = Task {
            try? await Task.sleep(for: Self.finishTimeout)
            socket?.cancel(with: .normalClosure, reason: nil)
        }
        await receiveTask?.value
        timeout.cancel()
        await teardown()
        state = .idle
    }

    private func receive(from socket: URLSessionWebSocketTask) -> Task<Void, Never> {
        Task { [weak self] in
            while let message = try? await socket.receive() {
                guard let self, let event = RemoteTranscriptEvent.parse(message) else { continue }
                switch event {
                case .ready:
                    break
                case .transcript(let turn, let text, let isFinal):
                    // Skip repeats and late partials for a turn that is already final.
                    guard !finalizedTurns.contains(turn) else { continue }
                    if isFinal { finalizedTurns.insert(turn) }
                    onResult?(text, isFinal)
                case .failure(let failure):
                    fail(failure)
                    return
                }
            }
            // The socket closed without an error message (Worker gone, Wi-Fi lost). After "end" this is
            // the normal finish and `fail` ignores it; while listening it means the session is lost.
            self?.fail(.upstream)
        }
    }

    private func fail(_ failure: RemoteTranscriptFailure) {
        guard state == .listening || state == .preparing else { return }
        Self.log.error("Voice Transcribe session ended: \(String(describing: failure), privacy: .public)")
        stopMic()
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        state = .idle
        onFailure?(failure)
    }

    private func stopMic() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        level = 0
    }

    private func teardown() async {
        stopMic()
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        receiveTask?.cancel()
        receiveTask = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Waits for the Worker's {"type":"ready"}, which it sends once Meta accepted the session.
    private static func waitForReady(_ socket: URLSessionWebSocketTask, timeout: Duration) async -> Bool {
        let once = ResumeOnce()
        return await withCheckedContinuation { continuation in
            once.set(continuation)
            Task {
                let message = try? await socket.receive()
                once.resume(message.flatMap { RemoteTranscriptEvent.parse($0) } == .ready)
            }
            Task {
                try? await Task.sleep(for: timeout)
                once.resume(false)
            }
        }
    }

    private nonisolated static func installTap(on input: AVAudioInputNode, sender: PCMSender) {
        input.installTap(onBus: 0, bufferSize: 4096, format: input.outputFormat(forBus: 0)) { buffer, _ in
            sender.process(buffer)
        }
    }
}

enum RemoteTranscriptFailure: Equatable, Sendable {
    /// Today's Meta budget is used up.
    case budget
    case upstream
}

/// One message from the Worker's /stt socket. See backend/src/stt/protocol.ts for the contract.
enum RemoteTranscriptEvent: Equatable, Sendable {
    case ready
    case transcript(turn: String, text: String, isFinal: Bool)
    case failure(RemoteTranscriptFailure)

    static func parse(_ message: URLSessionWebSocketTask.Message) -> RemoteTranscriptEvent? {
        switch message {
        case .string(let text): parse(Data(text.utf8))
        case .data(let data): parse(data)
        @unknown default: nil
        }
    }

    static func parse(_ data: Data) -> RemoteTranscriptEvent? {
        guard let wire = try? JSONDecoder().decode(Wire.self, from: data) else { return nil }
        switch wire.type {
        case "ready":
            return .ready
        case "transcript":
            guard let text = wire.text else { return nil }
            return .transcript(turn: wire.turn ?? "", text: text, isFinal: wire.final ?? false)
        case "error":
            return .failure(wire.code == "budget" ? .budget : .upstream)
        default:
            return nil
        }
    }

    private struct Wire: Decodable {
        let type: String
        let turn: String?
        let text: String?
        let final: Bool?
        let code: String?
    }
}

/// Resumes a continuation once, from whichever of several callbacks gets there first.
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Bool, Never>?

    func set(_ continuation: CheckedContinuation<Bool, Never>) {
        lock.withLock { self.continuation = continuation }
    }

    func resume(_ value: Bool) {
        lock.withLock {
            continuation?.resume(returning: value)
            continuation = nil
        }
    }
}

/// Converts mic buffers to 16 kHz 16-bit mono PCM and sends them to the Worker.
/// Runs on the audio render thread, so it holds no actor-isolated state.
private final class PCMSender: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let outputFormat: AVAudioFormat
    private let socket: URLSessionWebSocketTask
    private let onLevel: @Sendable (Float) -> Void

    init(
        from inputFormat: AVAudioFormat,
        socket: URLSessionWebSocketTask,
        onLevel: @escaping @Sendable (Float) -> Void
    ) throws {
        guard
            let outputFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true),
            let converter = AVAudioConverter(from: inputFormat, to: outputFormat)
        else { throw TranscriberError.unavailable }
        self.converter = converter
        self.outputFormat = outputFormat
        self.socket = socket
        self.onLevel = onLevel
    }

    func process(_ buffer: AVAudioPCMBuffer) {
        onLevel(AudioLevel.normalized(rms: AudioLevel.rms(buffer)))

        let ratio = outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 1
        guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }

        var consumed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, output.frameLength > 0, let samples = output.int16ChannelData?[0] else { return }
        let data = Data(bytes: samples, count: Int(output.frameLength) * MemoryLayout<Int16>.size)
        socket.send(.data(data)) { _ in }
    }
}
