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

/// Glasses view: a full-screen simulated concept of glasses with a display. The scene is a live view from
/// the glasses camera, or else the iPhone camera; a small panel of light floats in it, lower right like the
/// Meta Ray-Ban Display. The conversation carries on here with one next-step button at the bottom.
struct GlassesModeView: View {
    let listen: ListenModel
    let onClose: () -> Void

    @AppStorage(AppSettings.glassesEnabledKey) private var glassesEnabled = false
    @AppStorage(AppSettings.helpLevelKey) private var helpLevel: HelpLevel = .simple
    @Environment(DATGlassesCamera.self) private var camera
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var display = PhoneGlassesDisplay()
    @State private var feed = GlassesViewFeed.starting
    @State private var attempt = 0
    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "GlassesView")

    private struct FeedKey: Equatable {
        let glassesConnected: Bool
        let isActive: Bool
        let attempt: Int
    }

    private var glassesConnected: Bool { glassesEnabled && camera.status == .connected }

    private var content: LensContent {
        LensContent.forListen(listen.paraphrase, isListening: listen.isListening)
    }

    private var stage: ListenStage {
        let hasWords = !listen.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return .current(listening: listen.listeningState, hasWords: hasWords, paraphrase: listen.paraphrase, helpLevel: helpLevel)
    }

    var body: some View {
        ZStack {
            scene
            vignette
            GeometryReader { geometry in
                lens(width: min(geometry.size.width * 0.72, 360))
                    .padding(.trailing, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .offset(y: geometry.size.height * 0.08)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: display.content)
        }
        .ignoresSafeArea()
        .safeAreaInset(edge: .top) { topBar }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .task(id: FeedKey(glassesConnected: glassesConnected, isActive: scenePhase == .active, attempt: attempt)) {
            await runFeed()
        }
        .task(id: content) {
            await display.show(content)
        }
        .onChange(of: listen.paraphrase) { _, paraphrase in
            if case .simplified = paraphrase {
                AccessibilityNotification.Announcement("Simpler words are ready.").post()
            }
        }
    }

    /// The camera runs only while this view is open and the app is in front.
    private func runFeed() async {
        guard scenePhase == .active else {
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

    private var topBar: some View {
        HStack(alignment: .center, spacing: HT.Spacing.inner) {
            Label("Simulated", systemImage: "eyeglasses")
                .font(.ht(15, .bold, relativeTo: .footnote))
                .lineLimit(1)
                .accessibilityLabel("Glasses view, simulated")
                .foregroundStyle(HT.Palette.lensLight)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(HT.Palette.lensPanel, in: Capsule())
            Spacer()
            Button {
                onClose()
            } label: {
                Label("Phone view", systemImage: "iphone")
                    .font(.ht(17, .bold, relativeTo: .body))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 48)
                    .background(HT.Palette.surface, in: Capsule())
            }
            .foregroundStyle(HT.Palette.textPrimary)
            .accessibilityHint("Back to the Listen screen.")
        }
        .padding(.horizontal, HT.Spacing.screen)
        .padding(.top, 8)
    }

    /// The one next step, as on the Listen screen, and which camera the scene comes from.
    private var bottomBar: some View {
        VStack(spacing: 10) {
            Text(feed.caption)
                .font(.ht(15, relativeTo: .footnote))
                .foregroundStyle(HT.Palette.lensLight)
                .frame(maxWidth: .infinity, alignment: .leading)
            if feed.offersRetry {
                Button("Try the glasses camera again") { attempt += 1 }
                    .buttonStyle(HTSecondaryButtonStyle())
            }
            nextStep
        }
        .padding(16)
        .background(HT.Palette.lensPanel, in: RoundedRectangle(cornerRadius: HT.Radius.card, style: .continuous))
        // Over a camera scene, so the buttons use their dark colors even in light mode.
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, HT.Spacing.screen)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var nextStep: some View {
        switch stage {
        case .ready, .listening, .done:
            Button {
                Task { await listen.toggleListening() }
            } label: {
                Label(listenTitle, systemImage: listen.isListening ? "stop.fill" : "mic.fill")
            }
            .buttonStyle(HTPrimaryButtonStyle())
            .disabled(listen.listeningState == .preparing || listen.listeningState == .finishing)
        case .heard:
            Button {
                listen.startSimplifying()
            } label: {
                Label("Make it simpler", systemImage: "list.number")
            }
            .buttonStyle(HTPrimaryButtonStyle())
        case .simplifying:
            Button("Stop making it simpler") { listen.stopSimplifying() }
                .buttonStyle(HTSecondaryButtonStyle())
        }
    }

    private var listenTitle: String {
        switch listen.listeningState {
        case .listening: "Stop listening"
        case .preparing: "Getting ready…"
        case .finishing: "One moment…"
        case .idle, .failed: stage == .done ? "Listen more" : "Listen"
        }
    }

    @ViewBuilder
    private var scene: some View {
        Color.clear
            .overlay {
                switch feed {
                case .glasses:
                    if let frame = camera.liveFrame {
                        Image(uiImage: frame)
                            .resizable()
                            .scaledToFill()
                    } else {
                        HT.Palette.lensScene
                    }
                case .phone:
                    PhoneCameraPreview()
                case .starting, .plain:
                    HT.Palette.lensScene
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }

    /// Darker edges, as if looking through a lens.
    private var vignette: some View {
        RadialGradient(colors: [.clear, HT.Palette.lensScrim], center: .center, startRadius: 120, endRadius: 520)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The display: a small panel of light floating in the scene.
    private func lens(width: CGFloat) -> some View {
        let content = display.content
        return VStack(alignment: .leading, spacing: 8) {
            Text(content.headline)
                .font(.ht(20, .bold, relativeTo: .headline))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            if let sentence = content.sentence {
                Text(sentence)
                    .font(.ht(16, relativeTo: .subheadline))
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
        .padding(14)
        .frame(width: width, alignment: .leading)
        .background(HT.Palette.lensPanel, in: RoundedRectangle(cornerRadius: HT.Radius.control))
        .overlay(RoundedRectangle(cornerRadius: HT.Radius.control).stroke(HT.Palette.lensEdge))
        .shadow(color: HT.Palette.lensGlow, radius: 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Simulated glasses display")
    }
}

/// Reply pills on the simulated display. Smaller than HT.minTouch to fit the panel; the full-size replies
/// on the Listen screen do the same.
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
