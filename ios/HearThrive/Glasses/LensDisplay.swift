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

/// Meta Ray-Ban Display through DAT's MWDATDisplay. Not used yet: kept for real Display glasses, which are
/// unverified. TODO(verify): whether button presses reach onClick (MockDeviceKit's never did).
@MainActor
final class DATLensDisplay: GlassesDisplay {
    /// Called with the full words of a reply picked on the glasses.
    private let onReply: @MainActor @Sendable (String) -> Void
    private var lease: GlassesSessions.Lease?
    /// Kept while the display is open, in case the session relies on it.
    private var selector: AutoDeviceSelector?
    private var display: Display?
    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "Lens")

    init(onReply: @escaping @MainActor @Sendable (String) -> Void) {
        self.onReply = onReply
    }

    /// Opens the display on glasses that have one, sharing their session with the camera.
    /// False when there are none or the display doesn't start.
    func start() async -> Bool {
        // Never glasses without a display, such as Ray-Ban Meta worn alongside the simulated Display glasses.
        let selector = AutoDeviceSelector(wearables: Wearables.shared) { $0.supportsDisplay() }
        guard let lease = await GlassesSessions.shared.open(selector) else {
            Self.log.error("no display glasses found")
            return false
        }
        do {
            let display = try lease.session.addDisplay()
            display.start()
            self.lease = lease
            self.selector = selector
            self.display = display
            return true
        } catch {
            Self.log.error("lens start failed: \(String(describing: error), privacy: .public)")
            GlassesSessions.shared.close(lease)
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
        display = nil
        if let lease { GlassesSessions.shared.close(lease) }
        lease = nil
        selector = nil
    }

    /// The first reply is the primary action, so it has the focus when the content first shows.
    private func replyButtons(_ onReply: @escaping @MainActor @Sendable (String) -> Void) -> [Button] {
        LensContent.replies.enumerated().map { index, reply in
            let button = Button(label: reply.label, style: .secondary) {
                Task { @MainActor in onReply(reply.spoken) }
            }
            return index == 0 ? button.actionRole(.primary) : button
        }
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
                    for button in replyButtons(onReply) { button }
                }
            }
        }
    }
}
