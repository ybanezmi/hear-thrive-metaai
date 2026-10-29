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

/// "Glasses view" on the Listen screen, shown while Settings → Glasses view is on. A simulated concept:
/// the lens content over a live view from the glasses camera, or else the iPhone camera.
struct GlassesViewSection: View {
    let listen: ListenModel
    /// Glasses are switched on and connected, so their camera can be tried first.
    let usesGlasses: Bool

    @AppStorage(AppSettings.glassesViewKey) private var isOn = false
    @Environment(DATGlassesCamera.self) private var camera
    @Environment(\.scenePhase) private var scenePhase
    @State private var display = PhoneGlassesDisplay()
    @State private var feed = Feed.starting

    enum Feed {
        case starting, glasses, phone, none
    }

    private struct FeedKey: Equatable {
        let isOn: Bool
        let usesGlasses: Bool
        let isActive: Bool
    }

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
                        .overlay(alignment: .bottomLeading) { lens }
                        .clipShape(RoundedRectangle(cornerRadius: HT.Radius.card))
                    Text(caption)
                        .font(.ht(15, relativeTo: .footnote))
                        .foregroundStyle(HT.Palette.textMuted)
                }
            }
        }
        .task(id: FeedKey(isOn: isOn, usesGlasses: usesGlasses, isActive: scenePhase == .active)) {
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
        feed = .starting
        if usesGlasses, await camera.startLiveView() {
            feed = .glasses
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
            }
            await camera.stopLiveView()
        } else {
            feed = PhoneCameraPreview.isAvailable ? .phone : .none
        }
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
        case .starting, .none:
            HT.Palette.lensScene
        }
    }

    private var lens: some View {
        let content = display.content
        return VStack(alignment: .leading, spacing: 10) {
            Text(content.headline)
                .font(.ht(24, .bold, relativeTo: .title2))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            if let sentence = content.sentence {
                Text(sentence)
                    .font(.ht(17, relativeTo: .body))
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
            }
            if content.showsReplies {
                HStack(spacing: 8) {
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
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [.clear, HT.Palette.lensScrim], startPoint: .top, endPoint: .center))
    }

    private var caption: String {
        let source = switch feed {
        case .starting: "Connecting to your glasses camera…"
        case .glasses: "Seen through your glasses camera."
        case .phone: "Seen through this iPhone's camera."
        case .none: "No camera here, so the scene is plain."
        }
        return source + " Tap a reply to say it out loud on this iPhone."
    }
}

private struct LensButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ht(17, .semibold, relativeTo: .body))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: HT.minTouch)
            .background(HT.Palette.lensButtonFill, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
