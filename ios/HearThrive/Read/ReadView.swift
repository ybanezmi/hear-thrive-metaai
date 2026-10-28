import SwiftUI

/// "Read this for me": shows the text Muse Spark copied from the photo (verbatim style)
/// and the simpler words (paraphrase style). Opens straight into the glasses photo, or the iPhone camera
/// when there are no glasses.
struct ReadView: View {
    @State var model: ReadModel
    @AppStorage("helpLevel") private var helpLevel: HelpLevel = .simple
    @AppStorage("textScale") private var textScale = 1.0
    @AppStorage("readingSpeed") private var readingSpeed: ReadingSpeed = .slow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingPhoneCamera = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HT.Spacing.section) {
                    content
                }
                .padding(.horizontal, HT.Spacing.screen)
                .padding(.vertical, 16)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: model.state)
            }
            .background(HT.Palette.background.ignoresSafeArea())
            .foregroundStyle(HT.Palette.textPrimary)
            .navigationTitle("Read this for me")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        model.cancel()
                        dismiss()
                    }
                    .font(.ht(17, .bold, relativeTo: .body))
                }
            }
        }
        .onAppear { if model.state == .idle { takePhoto() } }
        .fullScreenCover(isPresented: $showingPhoneCamera) {
            PhoneCameraPicker { jpeg in
                showingPhoneCamera = false
                if let jpeg {
                    model.start(photo: jpeg)
                } else if model.state == .idle {
                    // Cancelled before anything was read: back to Listen.
                    dismiss()
                }
            }
            .ignoresSafeArea()
        }
        .onDisappear { model.cancel() }
        .sensoryFeedback(.success, trigger: model.state) { _, new in
            if case .done(.read, _) = new { true } else { false }
        }
        // A new speed takes effect straight away: read again from the start.
        .onChange(of: readingSpeed) { _, speed in
            if model.speaker.isSpeaking, let text = spokenText { model.speaker.speak(text, speed: speed) }
        }
    }

    /// Glasses when connected, otherwise the iPhone camera.
    private func takePhoto() {
        if model.usesGlasses {
            model.start()
        } else {
            useIPhoneCamera()
        }
    }

    private func useIPhoneCamera() {
        model.cancel()
        if PhoneCameraPicker.isAvailable { showingPhoneCamera = true }
    }

    /// What Read aloud says: the simpler words, or the copied text when there are none.
    private var spokenText: String? {
        switch model.state {
        case .done(.read(let result), _): result.simplified
        case .done(.copiedOnly(let text), _): text
        default: nil
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            readButton(title: "Read this for me")
        case .looking:
            progress("Looking through your glasses…")
        case .reading:
            progress("Reading…")
        case .done(.read(let result), let source):
            SeenTextBox(text: result.seenText, textScale: textScale)
            if helpLevel == .off {
                sourceLabel(source.copiedLabel)
                speakButton(result.seenText)
                readButton(title: "Read something else")
            } else {
                ParaphraseCard(
                    result: result.simplification,
                    source: source,
                    level: helpLevel,
                    textScale: textScale,
                    isSpeaking: model.speaker.isSpeaking,
                    readingSpeed: $readingSpeed,
                    onSpeak: { model.speaker.speak(result.simplified, speed: readingSpeed) },
                    onStopSpeaking: { model.speaker.stop() },
                    onStartOver: { model.start() },
                    startOverTitle: "Read something else"
                )
            }
        case .done(.copiedOnly(let text), let source):
            SeenTextBox(text: text, textScale: textScale)
            sourceLabel(source.copiedLabel)
            note("Couldn't make simpler words safely. These are the words I saw.")
            speakButton(text)
            readButton(title: "Read something else")
        case .done(.noText, _):
            note("I couldn't see any words. Look straight at the words, then try again.")
            readButton(title: "Try again")
        case .failed(let message):
            note(message)
            readButton(title: "Try again")
            // If the glasses won't connect, the iPhone camera still works.
            if model.usesGlasses && PhoneCameraPicker.isAvailable {
                Button(action: useIPhoneCamera) {
                    Label("Use the iPhone camera", systemImage: "camera.fill")
                        .frame(minHeight: HT.minTouch)
                }
                .buttonStyle(HTSecondaryButtonStyle())
            }
        }
    }

    private func sourceLabel(_ text: String) -> some View {
        Text(text)
            .font(.ht(15, relativeTo: .footnote))
            .foregroundStyle(HT.Palette.textMuted)
    }

    private func readButton(title: String) -> some View {
        Button(action: takePhoto) {
            Label(title, systemImage: model.usesGlasses ? "eyeglasses" : "camera.fill")
        }
        .buttonStyle(HTPrimaryButtonStyle())
    }

    private func speakButton(_ text: String) -> some View {
        Button(action: model.speaker.isSpeaking ? { model.speaker.stop() } : { model.speaker.speak(text, speed: readingSpeed) }) {
            Label(model.speaker.isSpeaking ? "Stop reading" : "Read aloud", systemImage: model.speaker.isSpeaking ? "stop.fill" : "speaker.wave.2.fill")
        }
        .buttonStyle(HTSecondaryButtonStyle())
    }

    private func progress(_ text: String) -> some View {
        HStack(spacing: HT.Spacing.inner) {
            ProgressView().tint(HT.Palette.accent)
            Text(text)
                .font(.ht(19, .semibold, relativeTo: .body))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Stop") { model.cancel() }
                .buttonStyle(HTSecondaryButtonStyle())
                .frame(width: 100)
        }
        .padding(.horizontal, 20)
        .frame(minHeight: HT.minTouch + 8)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(HT.Palette.accent, lineWidth: 2))
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.ht(19, .semibold, relativeTo: .body))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .background(HT.Palette.warningFill, in: RoundedRectangle(cornerRadius: HT.Radius.card))
    }
}

/// The copied text, styled like the exact words on the Listen screen.
private struct SeenTextBox: View {
    let text: String
    let textScale: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HTSectionLabel(text: "Words I saw")
            Text(text)
                .font(.ht(20 * textScale, relativeTo: .title3))
                .lineSpacing(6)
                .foregroundStyle(HT.Palette.textVerbatim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.card))
                .overlay(RoundedRectangle(cornerRadius: HT.Radius.card).stroke(HT.Palette.surfaceBorder))
                .textSelection(.enabled)
        }
    }
}
