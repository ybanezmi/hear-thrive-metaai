import Foundation
import Observation
import os

/// "Read this for me": one photo from the glasses → Muse Spark copies the text and writes simpler words.
/// The photo lives only in memory for this one request.
@MainActor
@Observable
final class ReadModel {
    enum State: Equatable {
        case idle
        /// Taking the photo with the glasses.
        case looking
        /// Waiting for Muse Spark.
        case reading
        case done(ReadOutcome)
        case failed(String)
    }

    typealias Reader = @Sendable (Data, SimplerLanguage) async throws -> ReadResponse

    private(set) var state: State = .idle
    let speaker: Speaker

    private let camera: any GlassesCamera
    private let reader: Reader?
    private var task: Task<Void, Never>?
    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "Read")

    static let failedMessage = "Couldn't read that. Try again."
    static let notConnectedMessage = "Connect your glasses in Settings first."
    static let noPermissionMessage = "Allow the glasses camera in Settings, then try again."
    static let noGlassesMessage = "Couldn't reach your glasses. Open them, put them on, and try again."
    static let updateMessage = "Your glasses need an update. Open the Meta AI app to update them."

    init(camera: any GlassesCamera, speaker: Speaker, reader: Reader?) {
        self.camera = camera
        self.speaker = speaker
        self.reader = reader
    }

    convenience init(camera: any GlassesCamera, speaker: Speaker, client: BackendClient? = try? .fromInfoPlist()) {
        var reader: Reader?
        if let client {
            reader = { jpeg, language in try await client.read(jpeg: jpeg, language: language) }
        }
        self.init(camera: camera, speaker: speaker, reader: reader)
    }

    var isBusy: Bool { state == .looking || state == .reading }

    func start(language: SimplerLanguage = AppSettings.simplerLanguage) {
        guard !isBusy else { return }
        speaker.stop()
        task = Task { await read(language: language) }
    }

    func cancel() {
        task?.cancel()
        task = nil
        speaker.stop()
        if isBusy { state = .idle }
    }

    func read(language: SimplerLanguage) async {
        guard let reader else {
            state = .failed(Self.failedMessage)
            return
        }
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

        state = .reading
        do {
            let response = try await reader(jpeg, language)
            guard !Task.isCancelled else { return }
            state = .done(ReadValidator.outcome(response))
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
extension ReadModel: Identifiable {}
