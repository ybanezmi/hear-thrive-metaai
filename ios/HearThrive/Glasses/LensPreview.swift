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
        // "Read this for me" may use these glasses too: their camera shows what the iPhone's back camera sees.
        glasses.services.camera.setCameraFeed(cameraFacing: .back)
        let lens = DATLensDisplay { spoken in
            // A reply picked on the glasses is for the other person: the iPhone says it out loud.
            speaker.speak(spoken, speed: .normal, output: .outLoud)
        }
        guard await lens.start() else {
            Self.log.error("lens didn't start")
            await MockDeviceKit.shared.disable()
            return
        }
        self.glasses = glasses
        self.lens = lens
        isRunning = true
        Self.log.info("simulated display started")
    }

    func stop() async {
        lens?.stop()
        lens = nil
        glasses = nil
        if MockDeviceKit.shared.isEnabled { await MockDeviceKit.shared.disable() }
        isRunning = false
    }

    func show(_ content: LensContent) async {
        await lens?.show(content)
    }

    func makePreviewView() -> UIView {
        glasses?.services.display.createPreviewView() ?? UIView()
    }

    /// Stands in for picking a button with the glasses' controls.
    /// TODO(verify): that sendClick identifies a button by its label.
    func tap(_ label: String) {
        _ = glasses?.services.display.sendClick(identifier: label)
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
                    Text("Simulate a tap on the glasses:")
                        .font(.ht(15, relativeTo: .footnote))
                        .foregroundStyle(HT.Palette.textMuted)
                    HStack(spacing: 8) {
                        ForEach(LensContent.replies, id: \.label) { reply in
                            Button(reply.label) { simulator.tap(reply.label) }
                                .buttonStyle(HTSecondaryButtonStyle())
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
