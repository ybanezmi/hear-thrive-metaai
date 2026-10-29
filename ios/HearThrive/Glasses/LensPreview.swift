import SwiftUI

#if DEBUG
import MWDATMockDevice
import os

/// Debug only: simulated Meta Ray-Ban Display glasses from DAT's MockDeviceKit, so the in-lens display
/// can be seen without the hardware. Always labelled as simulated.
@MainActor
@Observable
final class LensSimulator {
    private(set) var isRunning = false
    private var glasses: (any MockGlasses)?
    private var lens: DATLensDisplay?
    private var camera: DATGlassesCamera?
    private var speaker: Speaker?
    /// What the lens shows now.
    private var content: LensContent?
    private static let log = Logger(subsystem: "com.ginjikoibito.hearthrive", category: "LensSimulator")

    func start(camera: DATGlassesCamera, speaker: Speaker) async {
        guard !isRunning else { return }
        // The SDK must be set up before MockDeviceKit can pair a device.
        camera.activate()
        MockDeviceKit.shared.enable()
        let glasses: any MockGlasses
        do {
            glasses = try MockDeviceKit.shared.pairGlasses(model: .metaRayBanDisplay)
        } catch {
            Self.log.error("pair failed: \(String(describing: error), privacy: .public)")
            return
        }
        glasses.powerOn()
        glasses.unfold()
        glasses.don()
        // "Read this for me" must use real glasses, not these.
        camera.excludedDevices = [glasses.deviceIdentifier]
        self.speaker = speaker
        let lens = DATLensDisplay { [weak self] spoken in self?.replyPicked(spoken) }
        guard await lens.start() else {
            Self.log.error("lens didn't start")
            camera.excludedDevices = []
            await MockDeviceKit.shared.disable()
            return
        }
        self.glasses = glasses
        self.lens = lens
        self.camera = camera
        isRunning = true
        Self.log.info("simulated display started")
    }

    func stop() async {
        lens?.stop()
        lens = nil
        glasses = nil
        camera?.excludedDevices = []
        camera = nil
        speaker = nil
        content = nil
        if MockDeviceKit.shared.isEnabled { await MockDeviceKit.shared.disable() }
        isRunning = false
    }

    func show(_ content: LensContent) async {
        self.content = content
        await lens?.show(content)
    }

    func makePreviewView() -> UIView {
        glasses?.services.display.createPreviewView() ?? UIView()
    }

    /// Stands in for picking a reply on the glasses.
    /// TODO(verify): in SDK 1.0.1 MockDisplayKit's sendClick(identifier:) and MockInputKit's select() never reach
    /// a button's onClick, and navLeft/navRight don't move the preview's focus. So this says the reply itself.
    /// Real glasses call onClick.
    func pick(_ spoken: String) {
        guard content?.showsReplies == true else { return }
        replyPicked(spoken)
    }

    private func replyPicked(_ spoken: String) {
        // A reply picked on the glasses is for the other person: the iPhone says it out loud.
        Self.log.info("reply picked")
        speaker?.speak(spoken, speed: .normal, output: .outLoud)
    }
}

/// The lens preview on the Listen screen, shown while Settings → Simulated display glasses is on.
struct LensPreviewSection: View {
    let listen: ListenModel
    @AppStorage(AppSettings.lensSimulatorKey) private var isOn = false
    @Environment(DATGlassesCamera.self) private var camera
    @State private var simulator = LensSimulator()

    private var content: LensContent {
        LensContent.forListen(listen.paraphrase, isListening: listen.isListening)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isOn && simulator.isRunning {
                VStack(alignment: .leading, spacing: HT.Spacing.inner) {
                    HTSectionLabel(text: "Glasses display · simulated preview")
                    PreviewHost(simulator: simulator)
                        // The Meta Ray-Ban Display screen is square.
                        .aspectRatio(1, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: HT.Radius.card))
                        .accessibilityLabel("Simulated glasses display: \(content.headline)")
                    Text("Simulate picking a reply on the glasses:")
                        .font(.ht(15, relativeTo: .footnote))
                        .foregroundStyle(HT.Palette.textMuted)
                    HStack(spacing: 8) {
                        ForEach(LensContent.replies, id: \.label) { reply in
                            Button(reply.label) { simulator.pick(reply.spoken) }
                                .buttonStyle(HTSecondaryButtonStyle())
                                .disabled(!content.showsReplies)
                        }
                    }
                }
            }
        }
        .task(id: isOn) {
            if isOn {
                await simulator.start(camera: camera, speaker: listen.speaker)
                await simulator.show(content)
            } else {
                await simulator.stop()
            }
        }
        .onChange(of: content) { _, content in
            Task { await simulator.show(content) }
        }
    }
}

private struct PreviewHost: UIViewRepresentable {
    let simulator: LensSimulator

    func makeUIView(context: Context) -> UIView { simulator.makePreviewView() }
    func updateUIView(_ view: UIView, context: Context) {}
}
#else
/// Release builds have no simulated display.
struct LensPreviewSection: View {
    let listen: ListenModel
    var body: some View { EmptyView() }
}
#endif
