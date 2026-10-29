import Foundation
import Observation
import os

/// "Read this for me": one photo from the glasses → Muse Spark copies the text and writes simpler words.
/// In Offline mode, Apple Vision and Apple Intelligence do both on this iPhone instead.
/// Without glasses, the photo comes from the iPhone camera instead (ReadPhotoControl takes it, then calls start(photo:)).
/// The result goes into the Listen screen's exact words and simpler words (ListenModel.showRead).
/// The photo lives only in memory for this one request.
@MainActor
@Observable
final class ReadModel {
    enum State: Equatable {
        case idle
        /// Taking the photo with the glasses.
        case looking
        /// Waiting for Muse Spark, or for the on-device models.
        case reading
        /// source says who copied and simplified the text.
        case done(ReadOutcome, source: SimplificationSource)
        case failed(String)
    }

    typealias Reader = @Sendable (Data) async throws -> ReadResponse

    private(set) var state: State = .idle
    let speaker: Speaker

    /// nil when the photo comes from the iPhone camera.
    private let camera: (any GlassesCamera)?
    private let reader: Reader?
    private let offlineReader: Reader
    private let isOffline: @MainActor () -> Bool
    private var task: Task<Void, Never>?
    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "Read")

    static let failedMessage = "Couldn't read that. Try again."
    static let notConnectedMessage = "Connect your glasses in Settings first."
    static let noPermissionMessage = "Allow the glasses camera in Settings, then try again."
    static let noGlassesMessage = "Couldn't reach your glasses. Open them, put them on, and try again."
    static let updateMessage = "Your glasses need an update. Open the Meta AI app to update them."

    init(
        camera: (any GlassesCamera)?,
        speaker: Speaker,
        reader: Reader?,
        offlineReader: @escaping Reader = { jpeg in try await OnDeviceReader().read(jpeg) },
        isOffline: @escaping @MainActor () -> Bool = { AppSettings.offlineMode }
    ) {
        self.camera = camera
        self.speaker = speaker
        self.reader = reader
        self.offlineReader = offlineReader
        self.isOffline = isOffline
    }

    convenience init(camera: (any GlassesCamera)?, speaker: Speaker, client: BackendClient? = try? .fromInfoPlist()) {
        var reader: Reader?
        if let client {
            reader = { jpeg in try await client.read(jpeg: jpeg) }
        }
        self.init(camera: camera, speaker: speaker, reader: reader)
    }

    var isBusy: Bool { state == .looking || state == .reading }

    /// Whether start() takes the photo with the glasses. Otherwise the view takes one with the iPhone camera.
    var usesGlasses: Bool { camera != nil }

    /// Takes a photo with the glasses and reads it.
    func start() {
        guard !isBusy, usesGlasses else { return }
        speaker.stop()
        task = Task { await read() }
    }

    /// Reads a photo the user just took with the iPhone camera.
    func start(photo jpeg: Data) {
        guard !isBusy else { return }
        speaker.stop()
        task = Task { await read(photo: jpeg) }
    }

    func cancel() {
        task?.cancel()
        task = nil
        speaker.stop()
        if isBusy { state = .idle }
    }

    func read() async {
        guard let camera else { return }
        state = .looking
        let jpeg: Data
        do {
            jpeg = try await camera.takePhoto()
        } catch {
            Self.log.error("photo failed: \(String(describing: error), privacy: .public)")
            state = .failed(Self.message(for: error))
            return
        }
        guard !Task.isCancelled else { return }
        await read(photo: jpeg)
    }

    func read(photo jpeg: Data) async {
        // Read the setting now, so switching Offline mode applies to the next read.
        let offline = isOffline()
        let source: SimplificationSource = offline ? .onDeviceRead : .museSpark
        guard let reader = offline ? offlineReader : reader else {
            state = .failed(Self.failedMessage)
            return
        }
        state = .reading
        do {
            let response = try await reader(jpeg)
            guard !Task.isCancelled else { return }
            state = .done(ReadValidator.outcome(response), source: source)
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error("read failed: \(String(describing: type(of: error)), privacy: .public)")
            state = .failed(Self.failedMessage)
        }
    }

    private static func message(for error: GlassesError) -> String {
        switch error {
        case .notConnected: notConnectedMessage
        case .noCameraPermission: noPermissionMessage
        case .noGlasses: noGlassesMessage
        case .updateRequired: updateMessage
        case .captureFailed: failedMessage
        }
    }
}
