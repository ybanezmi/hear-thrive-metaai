import Foundation
import MWDATCore
import MWDATDisplay
import os

/// The in-lens display, behind a protocol so a different display can replace it.
@MainActor
protocol GlassesDisplay: AnyObject {
    func show(_ content: LensContent) async
    func stop()
}

/// Meta Ray-Ban Display through DAT's MWDATDisplay. Only tried against MockDeviceKit's simulated display
/// glasses so far; real Display glasses are unverified.
@MainActor
final class DATLensDisplay: GlassesDisplay {
    /// Called with the full words of a reply picked on the glasses.
    private let onReply: @MainActor @Sendable (String) -> Void
    private var session: DeviceSession?
    private var display: Display?
    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "Lens")

    init(onReply: @escaping @MainActor @Sendable (String) -> Void) {
        self.onReply = onReply
    }

    /// Opens a session with display glasses. False when none is available.
    func start() async -> Bool {
        do {
            // The selector needs a moment to find the glasses, as with the camera.
            let selector = AutoDeviceSelector(wearables: Wearables.shared)
            if selector.activeDevice == nil {
                guard await Self.waitForDevice(selector.activeDeviceStream()) else {
                    Self.log.error("no display glasses found")
                    return false
                }
            }
            let session = try Wearables.shared.createSession(deviceSelector: selector)
            let states = session.stateStream()
            try session.start()
            guard await Self.waitUntilStarted(states) else {
                Self.log.error("lens session didn't start")
                session.stop()
                return false
            }
            let display = try session.addDisplay()
            display.start()
            self.session = session
            self.display = display
            return true
        } catch {
            Self.log.error("lens start failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    func show(_ content: LensContent) async {
        guard let display else { return }
        do {
            try await display.send(view(for: content))
        } catch {
            Self.log.error("lens send failed: \(String(describing: error), privacy: .public)")
        }
    }

    func stop() {
        display?.stop()
        session?.stop()
        display = nil
        session = nil
    }

    private func view(for content: LensContent) -> FlexBox {
        let onReply = self.onReply
        return FlexBox(direction: .column, spacing: 12, padding: EdgeInsets(all: 16)) {
            Text(content.headline, style: .heading)
            if let sentence = content.sentence {
                Text(sentence, style: .body, color: .secondary)
            }
            if content.showsReplies {
                ButtonGroup {
                    for reply in LensContent.replies {
                        Button(label: reply.label, style: .secondary) {
                            Task { @MainActor in onReply(reply.spoken) }
                        }
                    }
                }
            }
        }
    }

    private static func waitForDevice(_ devices: AnyAsyncSequence<DeviceIdentifier?>) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await device in devices where device != nil { return true }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(10))
                return false
            }
            let found = await group.next() ?? false
            group.cancelAll()
            return found
        }
    }

    private static func waitUntilStarted(_ states: AsyncStream<DeviceSessionState>) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await state in states {
                    if state == .started { return true }
                    if state == .stopped { return false }
                }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(10))
                return false
            }
            let started = await group.next() ?? false
            group.cancelAll()
            return started
        }
    }
}
