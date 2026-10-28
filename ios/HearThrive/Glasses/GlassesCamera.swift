import Foundation
import MWDATCamera
import MWDATCore
import Observation
import UIKit
import os

/// Where the glasses are in setup, in the words the Settings screen uses.
enum GlassesStatus: Equatable, Sendable {
    /// The glasses switch is off, so the SDK isn't running.
    case off
    /// Meta AI isn't available, or the SDK couldn't start.
    case unavailable
    /// Ready to connect: HearThrive isn't registered with Meta AI yet.
    case notConnected
    case connecting
    case connected
}

enum GlassesError: Error, Equatable {
    case notConnected
    case noCameraPermission
    case noGlasses
    /// Meta AI says the glasses need a firmware update before apps can use them.
    case updateRequired
    case captureFailed
}

/// Takes one photo with the glasses camera. Behind a protocol so "Read this for me" (and later Communicate)
/// can be tested with a fake, and so a different camera can replace it.
@MainActor
protocol GlassesCamera: AnyObject {
    var status: GlassesStatus { get }
    /// One JPEG photo, at most about 1.4 MB. Never stored.
    func takePhoto() async throws(GlassesError) -> Data
}

/// The Meta glasses camera through the Wearables Device Access Toolkit (DAT).
/// The SDK starts only when the user switches glasses on, so nobody gets a Bluetooth prompt they didn't ask for.
@MainActor
@Observable
final class DATGlassesCamera: GlassesCamera {
    private(set) var status: GlassesStatus = .off
    /// Whether the camera permission has been granted in Meta AI. nil until checked.
    private(set) var cameraAllowed: Bool?

    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "Glasses")
    private var isConfigured = false
    private var registrationTask: Task<Void, Never>?
    /// Kept for as long as glasses are on, so it has already found the glasses when the user taps Read.
    private var selector: AutoDeviceSelector?
    private var deviceTask: Task<Void, Never>?
    /// Whether the SDK can see glasses it could open a session with right now.
    private(set) var glassesFound = false

    /// Starts the SDK once. Safe to call again.
    func activate() {
        guard !isConfigured else {
            if status == .off { status = Self.status(for: Wearables.shared.registrationState) }
            return
        }
        do {
            try Wearables.configure()
            isConfigured = true
        } catch {
            Self.log.error("configure failed: \(String(describing: error), privacy: .public)")
            status = .unavailable
            return
        }
        status = Self.status(for: Wearables.shared.registrationState)
        registrationTask = Task { [weak self] in
            for await state in Wearables.shared.registrationStateStream() {
                self?.status = Self.status(for: state)
            }
        }
        let selector = AutoDeviceSelector(wearables: Wearables.shared)
        self.selector = selector
        let activeDevices = selector.activeDeviceStream()
        deviceTask = Task { [weak self] in
            for await device in activeDevices {
                self?.glassesFound = device != nil
            }
        }
    }

    /// Glasses switched off: hide everything. The SDK can't be unloaded, so it just stops being used.
    func deactivate() {
        status = .off
    }

    /// Opens Meta AI so the user can approve HearThrive.
    func connect() async {
        guard isConfigured else { return }
        do {
            try await Wearables.shared.startRegistration()
        } catch {
            Self.log.error("registration failed: \(String(describing: error), privacy: .public)")
        }
    }

    func disconnect() async {
        guard isConfigured else { return }
        do {
            try await Wearables.shared.startUnregistration()
        } catch {
            Self.log.error("unregistration failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Opens Meta AI so the user can allow the camera. Only called after the user taps a button that says so.
    func allowCamera() async {
        guard status == .connected else { return }
        do {
            cameraAllowed = try await Wearables.shared.requestPermission(.camera) == .granted
        } catch {
            Self.log.error("camera permission failed: \(String(describing: error), privacy: .public)")
        }
    }

    func refreshCameraPermission() async {
        guard status == .connected else { return }
        cameraAllowed = (try? await Wearables.shared.checkPermissionStatus(.camera)) == .granted
    }

    /// Meta AI calls back with a URL after registration and permission requests.
    func handle(_ url: URL) {
        guard
            isConfigured,
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.queryItems?.contains(where: { $0.name == "metaWearablesAction" }) == true
        else { return }
        Task {
            do {
                _ = try await Wearables.shared.handleUrl(url)
            } catch {
                Self.log.error("handleUrl failed: \(String(describing: error), privacy: .public)")
            }
            await refreshCameraPermission()
        }
    }

    func takePhoto() async throws(GlassesError) -> Data {
        guard isConfigured, status == .connected else { throw .notConnected }
        let permission: PermissionStatus
        do {
            permission = try await Wearables.shared.checkPermissionStatus(.camera)
        } catch {
            Self.log.error("permission check failed: \(String(describing: error), privacy: .public)")
            throw .noGlasses
        }
        cameraAllowed = permission == .granted
        guard permission == .granted else { throw .noCameraPermission }

        guard let selector else { throw .notConnected }
        // The SDK needs a moment to find the glasses after launch or after they wake up.
        if selector.activeDevice == nil {
            Self.logDevices()
            if Self.needsUpdate() { throw .updateRequired }
            guard await Self.waitForDevice(selector.activeDeviceStream(), timeout: .seconds(10)) else {
                Self.logDevices()
                throw Self.needsUpdate() ? .updateRequired : .noGlasses
            }
        }

        let session: DeviceSession
        do {
            session = try Wearables.shared.createSession(deviceSelector: selector)
        } catch {
            Self.log.error("session failed: \(String(describing: error), privacy: .public)")
            throw .noGlasses
        }
        defer { session.stop() }
        // Subscribe before start() so the first transition isn't missed.
        let states = session.stateStream()
        do {
            try session.start()
        } catch {
            Self.log.error("session start failed: \(String(describing: error), privacy: .public)")
            throw .noGlasses
        }
        guard await Self.waitUntilStarted(states, timeout: .seconds(15)) else { throw .noGlasses }

        // Low frame rate and medium size give the clearest frames over Bluetooth; text needs clarity more than size.
        let config = StreamConfiguration(videoCodec: .raw, resolution: .medium, frameRate: 15)
        let camera: Camera
        do {
            guard let added = try session.addCamera(config: config) else { throw GlassesError.captureFailed }
            camera = added
        } catch {
            Self.log.error("camera failed: \(String(describing: error), privacy: .public)")
            throw .captureFailed
        }
        defer { camera.stop() }

        guard let jpeg = await PhotoCapture.take(from: camera.stream) else { throw .captureFailed }
        Self.log.info("photo taken")
        return jpeg
    }

    private static func waitForDevice(_ devices: AnyAsyncSequence<DeviceIdentifier?>, timeout: Duration) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await device in devices where device != nil { return true }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return false
            }
            let found = await group.next() ?? false
            group.cancelAll()
            return found
        }
    }

    private static func needsUpdate() -> Bool {
        Wearables.shared.devices.contains { Wearables.shared.deviceForIdentifier($0)?.compatibility() == .deviceUpdateRequired }
    }

    /// Why no glasses are eligible: states only, never names or identifiers.
    private static func logDevices() {
        let devices = Wearables.shared.devices.compactMap { Wearables.shared.deviceForIdentifier($0) }
        log.info("devices: \(devices.count, privacy: .public)")
        for device in devices {
            log.info("""
                device link=\(String(describing: device.linkState), privacy: .public) \
                compatibility=\(String(describing: device.compatibility()), privacy: .public) \
                hinge=\(String(describing: device.hingeState), privacy: .public) \
                worn=\(String(describing: device.donState), privacy: .public)
                """)
        }
    }

    private static func waitUntilStarted(_ states: AsyncStream<DeviceSessionState>, timeout: Duration) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await state in states {
                    if state == .started { return true }
                    if state == .stopped { return false }
                }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return false
            }
            let started = await group.next() ?? false
            group.cancelAll()
            return started
        }
    }

    private static func status(for state: RegistrationState) -> GlassesStatus {
        switch state {
        case .unavailable: .unavailable
        case .available: .notConnected
        case .registering: .connecting
        case .registered: .connected
        @unknown default: .unavailable
        }
    }
}

/// Gets one still from a camera stream. SDK callbacks arrive on its own threads, so this holds no actor state:
/// a lock guards a one-shot continuation.
private final class PhotoCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data?, Never>?
    private var finished = false
    private var askedForPhoto = false
    /// Use the next video frame instead of a photo: the photo request failed or is taking too long.
    private var wantsFrame = false
    private var tokens: [any AnyListenerToken] = []

    static func take(from stream: MWDATCamera.Stream, timeout: Duration = .seconds(15)) async -> Data? {
        let capture = PhotoCapture()
        let result = await withCheckedContinuation { continuation in
            capture.begin(stream, continuation: continuation, timeout: timeout)
        }
        await capture.cancelListeners()
        stream.stop()
        return result
    }

    private func begin(_ stream: MWDATCamera.Stream, continuation: CheckedContinuation<Data?, Never>, timeout: Duration) {
        lock.withLock { self.continuation = continuation }
        let listeners: [any AnyListenerToken] = [
            stream.statePublisher.listen { [self] state in
                guard state == .streaming else { return }
                let first = lock.withLock { () -> Bool in
                    defer { askedForPhoto = true }
                    return !askedForPhoto
                }
                guard first else { return }
                if !stream.capturePhoto(format: .jpeg) { lock.withLock { wantsFrame = true } }
                // A photo should arrive within a few seconds; after that, any good frame will do.
                Task { [self] in
                    try? await Task.sleep(for: .seconds(4))
                    lock.withLock { wantsFrame = true }
                }
            },
            stream.photoDataPublisher.listen { [self] photo in
                finish(JPEG.fit(photo.data))
            },
            stream.videoFramePublisher.listen { [self] frame in
                guard lock.withLock({ wantsFrame && !finished }) else { return }
                guard let image = frame.makeUIImage() else { return }
                finish(JPEG.fit(image))
            },
            stream.errorPublisher.listen { [self] _ in
                finish(nil)
            },
        ]
        lock.withLock { tokens = listeners }
        Task { [self] in
            try? await Task.sleep(for: timeout)
            finish(nil)
        }
        stream.start()
    }

    /// Resumes once. Later callbacks are ignored.
    private func finish(_ data: Data?) {
        let continuation = lock.withLock { () -> CheckedContinuation<Data?, Never>? in
            guard !finished else { return nil }
            finished = true
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume(returning: data)
    }

    private func cancelListeners() async {
        let tokens = lock.withLock { () -> [any AnyListenerToken] in
            defer { self.tokens = [] }
            return self.tokens
        }
        for token in tokens { await token.cancel() }
    }
}

/// Makes a JPEG small enough for the Worker's /read limit.
enum JPEG {
    static let maxBytes = 1_400_000
    static let maxLongSide: CGFloat = 1600

    /// Keeps a photo as it is only when it is already a small JPEG of at most maxLongSide pixels.
    /// A small file can still be high resolution, which costs more image tokens at Meta.
    static func fit(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let isJPEG = data.starts(with: [0xFF, 0xD8, 0xFF])
        if isJPEG, data.count <= maxBytes, longSide(image) <= maxLongSide { return data }
        return fit(image)
    }

    static func fit(_ image: UIImage) -> Data? {
        let scaled = downscaled(image)
        for quality in [0.8, 0.6, 0.4] {
            if let data = scaled.jpegData(compressionQuality: quality), data.count <= maxBytes { return data }
        }
        return nil
    }

    /// In pixels, whatever the image's point scale.
    private static func longSide(_ image: UIImage) -> CGFloat {
        max(image.size.width, image.size.height) * image.scale
    }

    private static func downscaled(_ image: UIImage) -> UIImage {
        let longSide = longSide(image)
        guard longSide > maxLongSide else { return image }
        let scale = maxLongSide / longSide
        let size = CGSize(width: image.size.width * image.scale * scale, height: image.size.height * image.scale * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
