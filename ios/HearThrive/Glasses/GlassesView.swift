import OSLog
import SwiftUI

/// The on-phone glasses view: what an in-lens display could show, drawn by the app. The only `GlassesDisplay`
/// in use; a real display implementation can replace it later.
@MainActor
@Observable
final class PhoneGlassesDisplay: GlassesDisplay {
    private(set) var content = LensContent.status("Ready")

    func show(_ content: LensContent) async {
        self.content = content
    }

    func stop() {}
}

/// Which camera the glasses view shows, and why, in the words under it.
enum GlassesViewFeed: Equatable {
    case starting
    case glasses
    /// The iPhone camera. `reason` says why the glasses camera isn't used; nil when glasses are switched off.
    case phone(reason: GlassesError?)
    /// No camera at all, as on the simulator.
    case plain(reason: GlassesError?)

    var caption: String {
        switch self {
        case .starting: "Connecting to your glasses camera…"
        case .glasses: "Seen through your glasses camera."
        case .phone(let reason): Self.join("Seen through this iPhone's camera.", Self.why(reason))
        case .plain(let reason): Self.join("No camera here, so the scene is plain.", Self.why(reason))
        }
    }

    /// Worth trying the glasses again: they're connected but didn't stream this time.
    var offersRetry: Bool {
        switch self {
        case .phone(let reason?), .plain(let reason?): reason != .notConnected
        default: false
        }
    }

    private static func why(_ reason: GlassesError?) -> String? {
        switch reason {
        case nil: nil
        case .notConnected: "Connect your glasses in Settings to see through them."
        case .noCameraPermission: "Allow the glasses camera in Settings to see through it."
        case .noGlasses: "Couldn't reach your glasses. Open them and put them on."
        case .updateRequired: "Your glasses need an update in the Meta AI app."
        case .captureFailed: "The glasses camera didn't start."
        }
    }

    private static func join(_ first: String, _ second: String?) -> String {
        [first, second].compactMap { $0 }.joined(separator: " ")
    }
}

/// "Glasses view" on the Listen screen, shown while Settings → Glasses view is on. A simulated concept:
/// a small display panel floating in a live view from the glasses camera, or else the iPhone camera.
struct GlassesViewSection: View {
    let listen: ListenModel

    @AppStorage(AppSettings.glassesViewKey) private var isOn = false
    @AppStorage(AppSettings.glassesEnabledKey) private var glassesEnabled = false
    @Environment(DATGlassesCamera.self) private var camera
    @Environment(\.scenePhase) private var scenePhase
    @State private var display = PhoneGlassesDisplay()
    @State private var feed = GlassesViewFeed.starting
    @State private var attempt = 0
    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "GlassesView")

    private struct FeedKey: Equatable {
        let isOn: Bool
        let glassesConnected: Bool
        let isActive: Bool
        let attempt: Int
    }

    private var glassesConnected: Bool { glassesEnabled && camera.status == .connected }

    private var content: LensContent {
        LensContent.forListen(listen.paraphrase, isListening: listen.isListening)
    }

    var body: some View {
        // A VStack, not a Group: .task on an empty Group never runs.
        VStack(alignment: .leading, spacing: 0) {
            if isOn {
                VStack(alignment: .leading, spacing: HT.Spacing.inner) {
                    HTSectionLabel(text: "Glasses view · simulated concept")
                    Color.clear
                        .aspectRatio(1, contentMode: .fit)
                        .overlay { scene }
                        .overlay { vignette }
                        .overlay {
                            GeometryReader { geometry in
                                lens(width: geometry.size.width * 0.64)
                                    .padding(18)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: HT.Radius.card))
                    Text(feed.caption + " Tap a reply to say it out loud on this iPhone.")
                        .font(.ht(15, relativeTo: .footnote))
                        .foregroundStyle(HT.Palette.textMuted)
                    if feed.offersRetry {
                        Button("Try the glasses camera again") { attempt += 1 }
                            .buttonStyle(HTSecondaryButtonStyle())
                    }
                }
            }
        }
        .task(id: FeedKey(isOn: isOn, glassesConnected: glassesConnected, isActive: scenePhase == .active, attempt: attempt)) {
            await runFeed()
        }
        .task(id: content) {
            await display.show(content)
        }
    }

    /// The camera runs only while the view is on screen and the app is in front.
    private func runFeed() async {
        guard isOn, scenePhase == .active else {
            await camera.stopLiveView()
            return
        }
        let reason: GlassesError?
        if !glassesEnabled {
            reason = nil
        } else if !glassesConnected {
            reason = .notConnected
        } else {
            feed = .starting
            reason = await camera.startLiveView()
            if reason == nil {
                feed = .glasses
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                }
                await camera.stopLiveView()
                return
            }
        }
        Self.log.info("glasses view uses the iPhone camera: \(String(describing: reason), privacy: .public)")
        feed = PhoneCameraPreview.isAvailable ? .phone(reason: reason) : .plain(reason: reason)
    }

    @ViewBuilder
    private var scene: some View {
        switch feed {
        case .glasses:
            if let frame = camera.liveFrame {
                Image(uiImage: frame)
                    .resizable()
                    .scaledToFill()
                    .accessibilityHidden(true)
            } else {
                HT.Palette.lensScene
            }
        case .phone:
            PhoneCameraPreview()
                .accessibilityHidden(true)
        case .starting, .plain:
            HT.Palette.lensScene
        }
    }

    /// Darker edges, as if looking through a lens.
    private var vignette: some View {
        RadialGradient(colors: [.clear, HT.Palette.lensScrim], center: .center, startRadius: 80, endRadius: 260)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The display: a small panel of light floating in the scene, lower right like the Meta Ray-Ban Display.
    private func lens(width: CGFloat) -> some View {
        let content = display.content
        return VStack(alignment: .leading, spacing: 8) {
            Text(content.headline)
                .font(.ht(18, .bold, relativeTo: .headline))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            if let sentence = content.sentence {
                Text(sentence)
                    .font(.ht(14, relativeTo: .subheadline))
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
            }
            if content.showsReplies {
                HStack(spacing: 6) {
                    ForEach(LensContent.replies, id: \.label) { reply in
                        Button(reply.label) {
                            // A reply is for the other person: the iPhone says it out loud.
                            listen.speaker.speak(reply.spoken, speed: .normal, output: .outLoud)
                        }
                        .buttonStyle(LensButtonStyle())
                        .accessibilityHint("Says it out loud")
                    }
                }
            }
        }
        .foregroundStyle(HT.Palette.lensLight)
        .padding(12)
        .frame(width: width, alignment: .leading)
        .background(HT.Palette.lensPanel, in: RoundedRectangle(cornerRadius: HT.Radius.control))
        .overlay(RoundedRectangle(cornerRadius: HT.Radius.control).stroke(HT.Palette.lensEdge))
        .shadow(color: HT.Palette.lensGlow, radius: 10)
    }
}

/// Reply pills on the simulated display. Smaller than HT.minTouch to fit the panel; the full-size reply
/// buttons above the glasses view do the same.
private struct LensButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ht(13, .semibold, relativeTo: .footnote))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(HT.Palette.lensButtonFill, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
