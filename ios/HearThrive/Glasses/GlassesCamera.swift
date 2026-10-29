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
    /// The latest glasses camera frame while the glasses view is on. Never stored.
    private(set) var liveFrame: UIImage?
    private var live: (feed: GlassesFeed, camera: Camera, lease: GlassesSessions.Lease)?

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
        // The glasses view already streams the camera: take the photo from that stream.
        if let live {
            guard let jpeg = await live.feed.photo() else { throw .captureFailed }
            Self.log.info("photo taken")
            return jpeg
        }
        let open = try await openCamera()
        let feed = GlassesFeed(stream: open.camera.stream, onFrame: nil)
        feed.start()
        let jpeg = await feed.photo()
        await feed.stop()
        open.camera.stop()
        GlassesSessions.shared.close(open.lease)
        guard let jpeg else { throw .captureFailed }
        Self.log.info("photo taken")
        return jpeg
    }

    /// Streams the glasses camera into `liveFrame` for the glasses view. Returns why it couldn't, or nil once streaming.
    func startLiveView() async -> GlassesError? {
        guard live == nil else { return nil }
        let open: (lease: GlassesSessions.Lease, camera: Camera)
        do {
            open = try await openCamera()
        } catch {
            Self.log.error("live view failed: \(String(describing: error), privacy: .public)")
            return error
        }
        let feed = GlassesFeed(stream: open.camera.stream) { [weak self] image in
            Task { @MainActor in self?.liveFrame = image }
        }
        feed.start()
        live = (feed, open.camera, open.lease)
        Self.log.info("live view started")
        return nil
    }

    func stopLiveView() async {
        guard let live else { return }
        self.live = nil
        await live.feed.stop()
        live.camera.stop()
        GlassesSessions.shared.close(live.lease)
        liveFrame = nil
    }

    /// Checks the permission, waits for the glasses and adds a camera to their session.
    /// The caller stops the camera and closes the lease.
    private func openCamera() async throws(GlassesError) -> (lease: GlassesSessions.Lease, camera: Camera) {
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
            guard await GlassesSessions.device(from: selector, timeout: .seconds(10)) != nil else {
                Self.logDevices()
                throw Self.needsUpdate() ? .updateRequired : .noGlasses
            }
        }

        guard let lease = await GlassesSessions.shared.open(selector) else { throw .noGlasses }
        // Low frame rate and medium size give the clearest frames over Bluetooth; text needs clarity more than size.
        let config = StreamConfiguration(videoCodec: .raw, resolution: .medium, frameRate: 15)
        do {
            guard let camera = try lease.session.addCamera(config: config) else { throw GlassesError.captureFailed }
            return (lease, camera)
        } catch {
            Self.log.error("camera failed: \(String(describing: error), privacy: .public)")
            GlassesSessions.shared.close(lease)
            throw .captureFailed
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

/// A running glasses camera stream. It keeps the latest frame, for the glasses view and as a fallback photo.
/// SDK callbacks arrive on its own threads, so this holds no actor state: a lock guards it.
final class GlassesFeed: @unchecked Sendable {
    private let stream: MWDATCamera.Stream
    private let onFrame: (@Sendable (UIImage) -> Void)?
    private let lock = NSLock()
    private var isStreaming = false
    private var latestFrame: UIImage?
    private var wantsPhoto = false
    private var takenPhoto: Data?
    private var tokens: [any AnyListenerToken] = []

    init(stream: MWDATCamera.Stream, onFrame: (@Sendable (UIImage) -> Void)?) {
        self.stream = stream
        self.onFrame = onFrame
    }

    func start() {
        let listeners: [any AnyListenerToken] = [
            stream.statePublisher.listen { [self] state in
                lock.withLock { isStreaming = state == .streaming }
            },
            stream.photoDataPublisher.listen { [self] photo in
                guard lock.withLock({ wantsPhoto }) else { return }
                let jpeg = JPEG.fit(photo.data)
                lock.withLock {
                    takenPhoto = jpeg
                    wantsPhoto = false
                }
            },
            stream.videoFramePublisher.listen { [self] frame in
                guard let image = frame.makeUIImage() else { return }
                lock.withLock { latestFrame = image }
                onFrame?(image)
            },
        ]
        lock.withLock { tokens = listeners }
        stream.start()
    }

    func stop() async {
        let tokens = lock.withLock { () -> [any AnyListenerToken] in
            defer { self.tokens = [] }
            return self.tokens
        }
        for token in tokens { await token.cancel() }
        stream.stop()
    }

    /// One JPEG: a photo when the glasses take one within a few seconds, otherwise the latest frame.
    func photo(timeout: Duration = .seconds(15)) async -> Data? {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        guard await wait(until: deadline, for: { $0.isStreaming }) else { return nil }
        lock.withLock {
            takenPhoto = nil
            wantsPhoto = true
        }
        if stream.capturePhoto(format: .jpeg) {
            let photoDeadline = min(deadline, clock.now + .seconds(4))
            if await wait(until: photoDeadline, for: { $0.takenPhoto != nil }) {
                return lock.withLock { takenPhoto }
            }
        }
        lock.withLock { wantsPhoto = false }
        guard await wait(until: deadline, for: { $0.latestFrame != nil }) else { return nil }
        return lock.withLock { latestFrame }.flatMap(JPEG.fit)
    }

    /// Checks every 0.1 s, so SDK callbacks never have to resume a continuation.
    private func wait(until deadline: ContinuousClock.Instant, for condition: (GlassesFeed) -> Bool) async -> Bool {
        while !lock.withLock({ condition(self) }) {
            guard ContinuousClock.now < deadline, !Task.isCancelled else { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return true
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
