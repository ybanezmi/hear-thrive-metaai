import SwiftUI

struct ListenView: View {
    @State private var model = ListenModel()
    @AppStorage("helpLevel") private var helpLevel: HelpLevel = .simple
    @AppStorage("textScale") private var textScale = 1.0
    @AppStorage("readingSpeed") private var readingSpeed: ReadingSpeed = .slow
    /// Set later by the personal profile; the greeting works without it.
    @AppStorage("preferredName") private var preferredName = ""
    @State private var showingSettings = false
    @AppStorage(AppSettings.glassesEnabledKey) private var glassesEnabled = false
    @Environment(DATGlassesCamera.self) private var glasses

    @AppStorage(AppSettings.lensSimulatorKey) private var lensSimulator = false

    /// Glasses are switched on and connected; otherwise "Read this for me" uses the iPhone camera.
    private var usesGlasses: Bool { glassesEnabled && glasses.status == .connected && !simulatingGlasses }

    /// While MockDeviceKit's simulated display glasses are on, the SDK can't see real glasses.
    private var simulatingGlasses: Bool {
        #if DEBUG
        lensSimulator
        #else
        false
        #endif
    }

    private var greeting: String {
        let name = preferredName.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Hello!" : "Hello, \(name)!"
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isTyping: Bool
    @State private var isConfirmingClear = false
    /// Visible scroll height, so the exact-words box can fill the space above the bottom bar.
    @State private var visibleHeight: CGFloat = 0
    @State private var scrollPosition = ScrollPosition(idType: String.self)
    private static let resultID = "result"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HT.Spacing.section) {
                header
                VStack(spacing: 8) {
                    ListeningCard(state: model.listeningState, level: model.level) {
                        Task { await model.toggleListening() }
                    }
                    if model.isListening {
                        Text(model.engine.label)
                            .font(.ht(15, relativeTo: .footnote))
                            .foregroundStyle(HT.Palette.textMuted)
                    }
                }
                // Listen stays the main flow; reading is one tap away, with the glasses or else the iPhone camera.
                if usesGlasses || PhoneCameraPicker.isAvailable {
                    ReadPhotoControl(listen: model, glasses: glasses, usesGlasses: usesGlasses)
                }
                TranscriptField(model: model, textScale: textScale, isFocused: $isTyping) {
                    isConfirmingClear = true
                }
                // The user decides how much help they get.
                HTSegmentedPicker(label: "How much help", options: HelpLevel.allCases, selection: $helpLevel, title: \.title)
                if helpLevel == .off {
                    Text("Help is off. You'll see only the exact words.")
                        .font(.ht(19, relativeTo: .body))
                        .foregroundStyle(HT.Palette.textMuted)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 24)
                } else {
                    resultSection
                        .id(Self.resultID)
                }
                LensPreviewSection(listen: model)
            }
            .padding(.horizontal, HT.Spacing.screen)
            .padding(.vertical, 16)
            .frame(minHeight: visibleHeight, alignment: .top)
            // Tapping anywhere outside the field closes the keyboard. Buttons and the field still get their own taps.
            .contentShape(Rectangle())
            .onTapGesture { isTyping = false }
            .animation(reduceMotion ? nil : .spring(duration: 0.4), value: model.paraphrase)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: helpLevel)
        }
        .scrollPosition($scrollPosition)
        // The scroll view's height already excludes the safe areas, the bottom bar and the keyboard.
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { visibleHeight = $0 }
        // Simplify stays within thumb reach and doesn't move when the text grows.
        .safeAreaInset(edge: .bottom) {
            if helpLevel != .off {
                bottomBar
            }
        }
        .background(HT.Palette.background.ignoresSafeArea())
        .foregroundStyle(HT.Palette.textPrimary)
        .sensoryFeedback(.success, trigger: model.paraphrase) { _, new in
            if case .simplified = new { true } else { false }
        }
        .sensoryFeedback(trigger: model.isListening) { _, listening in
            listening ? .start : .stop
        }
        // Close the keyboard once simplifying starts, so the result has room.
        .onChange(of: model.paraphrase) { _, paraphrase in
            if paraphrase != .none { isTyping = false }
            // Bring the result (or the "keep the exact words" note) into view, so Read aloud is visible.
            switch paraphrase {
            case .simplified, .unavailable:
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) {
                    scrollPosition.scrollTo(id: Self.resultID, anchor: .top)
                }
            case .none, .loading:
                break
            }
        }
        // Clear and Start over both lose the exact words for good, so ask first, in plain words.
        .alert("Clear these words?", isPresented: $isConfirmingClear) {
            Button("Clear", role: .destructive) { model.startOver() }
            Button("Keep", role: .cancel) {}
        } message: {
            Text("The exact words and the simpler words will be removed.")
        }
        // A new speed takes effect straight away: read again from the start.
        .onChange(of: readingSpeed) { _, speed in
            if case .simplified(let result, _) = model.paraphrase, model.speaker.isSpeaking(result.simplified) {
                model.speaker.speak(result.simplified, speed: speed)
            }
        }
        .onChange(of: model.isListening) { _, listening in
            AccessibilityNotification.Announcement(listening ? "Listening" : "Stopped listening").post()
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(greeting)
                    .font(.ht(19, .semibold, relativeTo: .title3))
                    .foregroundStyle(HT.Palette.textMuted)
                Label {
                    Text("Listen")
                } icon: {
                    Image(systemName: "ear")
                        .foregroundStyle(HT.Palette.accent)
                }
                .font(.ht(34, .extraBold, relativeTo: .largeTitle))
                .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            TextSizeButton(label: "A", size: 16, accessibility: "Smaller text") {
                textScale = max(HT.textScaleRange.lowerBound, textScale - 0.15)
            }
            TextSizeButton(label: "A", size: 24, accessibility: "Larger text") {
                textScale = min(HT.textScaleRange.upperBound, textScale + 0.15)
            }
            HeaderIconButton(systemImage: "gearshape.fill", accessibility: "Settings") {
                showingSettings = true
            }
        }
    }

    /// Simplify, or Simplifying with Stop in the same place. Hidden once there's a result to read.
    @ViewBuilder
    private var bottomBar: some View {
        switch model.paraphrase {
        case .none:
            SimplifyButton(model: model)
                .padding(.horizontal, HT.Spacing.screen)
                .padding(.vertical, 12)
                .background(HT.Palette.background)
        case .loading:
            HStack(spacing: HT.Spacing.inner) {
                Image(systemName: "sparkles")
                    .font(.ht(22, .bold))
                    .foregroundStyle(HT.Palette.accent)
                    .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                    .accessibilityHidden(true)
                Text("Simplifying…")
                    .font(.ht(19, .semibold, relativeTo: .body))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Stop") { model.stopSimplifying() }
                    .buttonStyle(HTSecondaryButtonStyle())
                    .frame(width: 100)
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 64)
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(HT.Palette.accent, lineWidth: 2))
            .padding(.horizontal, HT.Spacing.screen)
            .padding(.vertical, 12)
            .background(HT.Palette.background)
        case .simplified, .unavailable:
            EmptyView()
        }
    }

    @ViewBuilder
    private var resultSection: some View {
        switch model.paraphrase {
        case .none, .loading:
            EmptyView()
        case .simplified(let result, let source):
            ParaphraseCard(
                result: result,
                source: source,
                level: helpLevel,
                textScale: textScale,
                isSpeaking: model.speaker.isSpeaking(result.simplified),
                readingSpeed: $readingSpeed,
                onSpeak: { model.speaker.speak(result.simplified, speed: readingSpeed) },
                onStopSpeaking: { model.speaker.stop() },
                onStartOver: { isConfirmingClear = true }
            )
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
            ReplySection(suggested: ReplyOptions.suggested(result, source: model.transcript), speaker: model.speaker)
                // A new result starts with no reply chosen.
                .id(result)
                .transition(.opacity.combined(with: .offset(y: 12)))
        case .unavailable(let message):
            VStack(alignment: .leading, spacing: HT.Spacing.inner) {
                Label(message, systemImage: "info.circle.fill")
                    .font(.ht(19, .semibold, relativeTo: .body))
                Button("Try again") { model.startSimplifying() }
                    .buttonStyle(HTSecondaryButtonStyle())
            }
            .padding(20)
            .background(HT.Palette.warningFill, in: RoundedRectangle(cornerRadius: HT.Radius.card))
            // Replying still works without simpler words.
            ReplySection(suggested: [], speaker: model.speaker)
                .transition(.opacity.combined(with: .offset(y: 12)))
        }
    }
}

/// Its own view so typing re-renders only the field, not the whole screen.
private struct TranscriptField: View {
    @Bindable var model: ListenModel
    let textScale: Double
    var isFocused: FocusState<Bool>.Binding
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HTSectionLabel(text: "Exact words")
                Spacer()
                if !model.transcript.isEmpty {
                    Button(action: onClear) {
                        Label("Clear", systemImage: "xmark.circle.fill")
                            .font(.ht(17, .semibold, relativeTo: .body))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .foregroundStyle(HT.Palette.textMuted)
                    .accessibilityLabel("Clear exact words")
                }
            }
            // Same height with or without Clear, so the box doesn't jump when the first word appears.
            .frame(minHeight: 44)
            // Filled live by the transcriber; still editable so a carer can correct or type.
            TextField(
                "Exact words",
                text: $model.transcript,
                prompt: Text("Their words will appear here.").foregroundStyle(HT.Palette.textMuted),
                axis: .vertical
            )
                .font(.ht(20 * textScale, relativeTo: .title3))
                .lineSpacing(6)
                .foregroundStyle(HT.Palette.textVerbatim)
                .lineLimit(3...10)
                .frame(maxHeight: .infinity, alignment: .top)
                .focused(isFocused)
                // English autocorrect would "fix" Cebuano words, and predictions add keyboard load time.
                .autocorrectionDisabled()
                .padding(16)
                .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.card))
                .overlay(RoundedRectangle(cornerRadius: HT.Radius.card).stroke(HT.Palette.surfaceBorder))
                // The box is taller than the text, so a tap anywhere in it starts typing.
                .contentShape(RoundedRectangle(cornerRadius: HT.Radius.card))
                .onTapGesture { isFocused.wrappedValue = true }
                .accessibilityLabel("Exact words")
        }
    }
}

/// Its own view so only this button, not the whole screen, re-renders on each keystroke.
private struct SimplifyButton: View {
    let model: ListenModel

    var body: some View {
        Button {
            model.startSimplifying()
        } label: {
            Label("Simplify", systemImage: "sparkles")
        }
        .buttonStyle(HTPrimaryButtonStyle())
        .disabled(model.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}

private struct TextSizeButton: View {
    let label: String
    let size: CGFloat
    let accessibility: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.ht(size, .bold))
                .frame(width: 48, height: 48)
                .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(HT.Palette.surfaceBorder))
        }
        .foregroundStyle(HT.Palette.textPrimary)
        .accessibilityLabel(accessibility)
    }
}

/// Same size and style as the text-size buttons, with an icon.
private struct HeaderIconButton: View {
    let systemImage: String
    let accessibility: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.ht(20, .bold))
                .frame(width: 48, height: 48)
                .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(HT.Palette.surfaceBorder))
        }
        .foregroundStyle(HT.Palette.textPrimary)
        .accessibilityLabel(accessibility)
    }
}

#Preview("Light") {
    ListenView().environment(DATGlassesCamera()).preferredColorScheme(.light)
}

#Preview("Dark") {
    ListenView().environment(DATGlassesCamera()).preferredColorScheme(.dark)
}
