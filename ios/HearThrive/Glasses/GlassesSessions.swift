import MWDATCore
import os

/// The SDK allows one session per pair of glasses: a second `createSession` fails with `sessionAlreadyExists`.
/// So the camera and the in-lens display share it, and it stops when the last one is done with it.
@MainActor
final class GlassesSessions {
    static let shared = GlassesSessions()

    /// One user's hold on a shared session. Give it back with `close(_:)`.
    struct Lease {
        let device: DeviceIdentifier
        let session: DeviceSession
    }

    private var open: [DeviceIdentifier: (session: DeviceSession, users: Int)] = [:]
    private var starting: [DeviceIdentifier: Task<DeviceSession?, Never>] = [:]
    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "GlassesSessions")

    /// Waits for the selector to find glasses, then joins their session or starts one. nil when there are none
    /// or the session doesn't start.
    func open(_ selector: any DeviceSelector, timeout: Duration = .seconds(10)) async -> Lease? {
        guard let device = await Self.device(from: selector, timeout: timeout) else { return nil }
        if let entry = open[device], entry.session.state != .started {
            // Ended on its own, for example when the glasses were taken off.
            entry.session.stop()
            open[device] = nil
        }
        if open[device] == nil {
            let task = starting[device] ?? Task {
                let session = await Self.start(selector)
                if let session { self.open[device] = (session, 0) }
                self.starting[device] = nil
                return session
            }
            starting[device] = task
            guard await task.value != nil else { return nil }
        }
        guard var entry = open[device] else { return nil }
        entry.users += 1
        open[device] = entry
        return Lease(device: device, session: entry.session)
    }

    func close(_ lease: Lease) {
        guard var entry = open[lease.device], entry.session === lease.session else { return }
        entry.users -= 1
        if entry.users > 0 {
            open[lease.device] = entry
        } else {
            entry.session.stop()
            open[lease.device] = nil
        }
    }

    private static func start(_ selector: any DeviceSelector) async -> DeviceSession? {
        let session: DeviceSession
        do {
            session = try Wearables.shared.createSession(deviceSelector: selector)
        } catch {
            log.error("session failed: \(String(describing: error), privacy: .public)")
            return nil
        }
        // Subscribe before start() so the first transition isn't missed.
        let states = session.stateStream()
        do {
            try session.start()
        } catch {
            log.error("session start failed: \(String(describing: error), privacy: .public)")
            return nil
        }
        guard await waitUntilStarted(states, timeout: .seconds(15)) else {
            log.error("session didn't start")
            session.stop()
            return nil
        }
        return session
    }

    /// The selector needs a moment to find the glasses after launch or after they wake up.
    static func device(from selector: any DeviceSelector, timeout: Duration) async -> DeviceIdentifier? {
        if let device = selector.activeDevice { return device }
        let devices = selector.activeDeviceStream()
        return await withTaskGroup(of: DeviceIdentifier?.self) { group in
            group.addTask {
                for await device in devices {
                    if let device { return device }
                }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let found = await group.next() ?? nil
            group.cancelAll()
            return found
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
}
