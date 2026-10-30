import SwiftUI

/// "Read text aloud" on the Listen screen: takes a photo with the glasses, or else the iPhone camera,
/// and puts the words it reads into the exact words, with their simpler words below as usual.
struct ReadPhotoControl: View {
    let listen: ListenModel
    let glasses: DATGlassesCamera
    /// Glasses are switched on and connected; otherwise the iPhone camera is used.
    let usesGlasses: Bool

    @AppStorage(AppSettings.helpLevelKey) private var helpLevel: HelpLevel = .simple
    @AppStorage(AppSettings.readingSpeedKey) private var readingSpeed: ReadingSpeed = .slow
    @State private var reader: ReadModel?
    @State private var message: String?
    /// After a glasses problem, offer the iPhone camera instead.
    @State private var offerPhoneCamera = false
    @State private var showingPhoneCamera = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let noTextMessage = "I couldn't see any words. Try again, closer to the words."

    var body: some View {
        VStack(alignment: .leading, spacing: HT.Spacing.inner) {
            if let reader, reader.isBusy {
                progress(reader.state == .looking ? "Looking through your glasses…" : "Reading the words…")
            } else {
                Button { start(withGlasses: usesGlasses) } label: {
                    Label("Read text aloud", systemImage: usesGlasses ? "eyeglasses" : "camera.fill")
                        .frame(minHeight: HT.minTouch)
                }
                .buttonStyle(HTSecondaryButtonStyle())
            }
            if let message {
                Text(message)
                    .font(.ht(19, .semibold, relativeTo: .body))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .background(HT.Palette.warningFill, in: RoundedRectangle(cornerRadius: HT.Radius.card))
                if offerPhoneCamera && PhoneCameraPicker.isAvailable {
                    Button { start(withGlasses: false) } label: {
                        Label("Use the iPhone camera", systemImage: "camera.fill")
                            .frame(minHeight: HT.minTouch)
                    }
                    .buttonStyle(HTSecondaryButtonStyle())
                }
            }
        }
        .onChange(of: reader?.state) { _, state in handle(state) }
        .fullScreenCover(isPresented: $showingPhoneCamera) {
            PhoneCameraPicker { jpeg in
                showingPhoneCamera = false
                if let jpeg { reader?.start(photo: jpeg) } else { reader = nil }
            }
            .ignoresSafeArea()
        }
    }

    private func start(withGlasses: Bool) {
        message = nil
        offerPhoneCamera = false
        listen.speaker.stop()
        let reader = ReadModel(camera: withGlasses ? glasses : nil, speaker: listen.speaker)
        self.reader = reader
        if withGlasses {
            reader.start()
        } else if PhoneCameraPicker.isAvailable {
            showingPhoneCamera = true
        } else {
            self.reader = nil
        }
    }

    private func handle(_ state: ReadModel.State?) {
        guard let state, let reader else { return }
        switch state {
        case .idle, .looking, .reading:
            return
        case .done(.noText, _):
            message = Self.noTextMessage
        case .done(let outcome, let source):
            Task {
                await listen.showRead(outcome, source: source)
                if let spoken = outcome.spokenText(helpLevel: helpLevel) {
                    listen.speaker.speak(spoken, speed: readingSpeed)
                }
            }
        case .failed(let failure):
            message = failure
        }
        offerPhoneCamera = message != nil && reader.usesGlasses
        self.reader = nil
    }

    private func progress(_ text: String) -> some View {
        HStack(spacing: HT.Spacing.inner) {
            Image(systemName: reader?.usesGlasses == true ? "eyeglasses" : "camera.fill")
                .font(.ht(22, .bold))
                .foregroundStyle(HT.Palette.accent)
                .symbolEffect(.pulse, isActive: !reduceMotion)
                .accessibilityHidden(true)
            Text(text)
                .font(.ht(19, .semibold, relativeTo: .body))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Stop") {
                reader?.cancel()
                reader = nil
            }
            .buttonStyle(HTSecondaryButtonStyle())
            .frame(width: 100)
        }
        .padding(.horizontal, 20)
        .frame(minHeight: HT.minTouch + 8)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(HT.Palette.accent, lineWidth: 2))
    }
}
