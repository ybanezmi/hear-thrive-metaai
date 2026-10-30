import SwiftUI

/// Listen: one main next step at a time. Listen, then Stop listening, then Make it simpler, then read or reply.
/// Less-used things (a photo, the glasses view) wait under "More" when nothing else is going on.
struct ListenView: View {
    @State private var model = ListenModel()
    @AppStorage(AppSettings.helpLevelKey) private var helpLevel: HelpLevel = .simple
    @AppStorage("textScale") private var textScale = 1.0
    @AppStorage(AppSettings.readingSpeedKey) private var readingSpeed: ReadingSpeed = .slow
    /// Set later by the personal profile; the greeting works without it.
    @AppStorage("preferredName") private var preferredName = ""
    @State private var showingSettings = false
    @AppStorage(AppSettings.glassesViewKey) private var glassesViewEnabled = false
    @State private var showingGlassesView = false
    /// The whole screen turns like a card, so the glasses view reads as a separate simulation, not part of the app.
    @State private var flipAngle = 0.0
    /// Visible scroll height, so More can sit at the bottom of the screen.
    @State private var visibleHeight: CGFloat = 0
    /// "Type their words instead" opens the exact-words box before anything is heard.
    @State private var showingTyping = false
    @State private var showingReplies = false
    @AppStorage(AppSettings.glassesEnabledKey) private var glassesEnabled = false
    @Environment(DATGlassesCamera.self) private var glasses

    /// Glasses are switched on and connected; otherwise "Read text aloud" uses the iPhone camera.
    private var usesGlasses: Bool { glassesEnabled && glasses.status == .connected }

    private var greeting: String {
        let name = preferredName.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Hello!" : "Hello, \(name)!"
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isTyping: Bool
    @State private var isConfirmingClear = false
    @State private var scrollPosition = ScrollPosition(idType: String.self)
    private static let resultID = "result"
    private static let responsesID = "responses"

    private var hasWords: Bool { !model.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var stage: ListenStage {
        .current(listening: model.listeningState, hasWords: hasWords, paraphrase: model.paraphrase, helpLevel: helpLevel)
    }

    var body: some View {
        ZStack {
            phoneSide
                .opacity(showingGlassesView ? 0 : 1)
                .allowsHitTesting(!showingGlassesView)
                .accessibilityHidden(showingGlassesView)
            if showingGlassesView {
                GlassesModeView(listen: model) { flip(toGlasses: false) }
            }
        }
        .rotation3DEffect(.degrees(flipAngle), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .background(HT.Palette.lensScene.ignoresSafeArea())
    }

    /// Turns to edge-on, swaps sides out of sight, then turns the new side in. Reduce Motion gets a plain fade.
    private func flip(toGlasses: Bool) {
        let announcement = toGlasses ? "Glasses view, simulated." : "Phone view."
        guard !reduceMotion else {
            withAnimation(.easeInOut(duration: 0.2)) { showingGlassesView = toGlasses }
            AccessibilityNotification.Announcement(announcement).post()
            return
        }
        withAnimation(.easeIn(duration: 0.25), completionCriteria: .logicallyComplete) {
            flipAngle = 90
        } completion: {
            showingGlassesView = toGlasses
            flipAngle = -90
            Task {
                // One frame edge-on, so the jump to the far side isn't merged into the turn back.
                try? await Task.sleep(for: .milliseconds(16))
                withAnimation(.easeOut(duration: 0.3)) { flipAngle = 0 }
                AccessibilityNotification.Announcement(announcement).post()
            }
        }
    }

    private var phoneSide: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HT.Spacing.section) {
                header
                VStack(spacing: 8) {
                    ListeningCard(state: model.listeningState, level: model.level, compact: stage.listenIsSecondary) {
                        Task { await model.toggleListening() }
                    }
                    if model.isListening {
                        Text(model.engine.label)
                            .font(.ht(15, relativeTo: .footnote))
                            .foregroundStyle(HT.Palette.textMuted)
                    }
                }
                if hasWords || stage == .listening || showingTyping {
                    TranscriptField(model: model, textScale: textScale, isShort: stage == .done, isFocused: $isTyping) {
                        isConfirmingClear = true
                    }
                } else {
                    Button {
                        showingTyping = true
                        Task { isTyping = true }
                    } label: {
                        Label("Type their words instead", systemImage: "keyboard")
                            .frame(minHeight: HT.minTouch)
                    }
                    .buttonStyle(HTSecondaryButtonStyle())
                }
                if helpLevel != .off {
                    resultSection
                        .id(Self.resultID)
                }
                if stage == .done {
                    replyStep
                        .id(Self.responsesID)
                }
                // Only when nothing else is going on, so it never competes with the conversation.
                if (stage == .ready || stage == .done) && hasMore {
                    Spacer(minLength: 0)
                    moreSection
                }
            }
            .padding(.horizontal, HT.Spacing.screen)
            .padding(.vertical, 16)
            .frame(minHeight: visibleHeight, alignment: .top)
            // Tapping anywhere outside the field closes the keyboard. Buttons and the field still get their own taps.
            .contentShape(Rectangle())
            .onTapGesture { isTyping = false }
            .animation(reduceMotion ? nil : .spring(duration: 0.4), value: stage)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: showingReplies)
        }
        .scrollPosition($scrollPosition)
        // The scroll view's height already excludes the safe areas, the bottom bar and the keyboard.
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { visibleHeight = $0 }
        // The next step stays within thumb reach and doesn't move when the text grows.
        .safeAreaInset(edge: .bottom) {
            bottomBar
        }
        .background(HT.Palette.background.ignoresSafeArea())
        .foregroundStyle(HT.Palette.textPrimary)
        .sensoryFeedback(.success, trigger: model.paraphrase) { _, new in
            if case .simplified = new { true } else { false }
        }
        .sensoryFeedback(trigger: model.isListening) { _, listening in
            listening ? .start : .stop
        }
        .onChange(of: model.paraphrase) { _, paraphrase in
            // Close the keyboard once simplifying starts, so the result has room.
            if paraphrase != .none { isTyping = false }
            switch paraphrase {
            case .simplified:
                AccessibilityNotification.Announcement("Simpler words are ready.").post()
            case .unavailable(let message):
                AccessibilityNotification.Announcement(message).post()
            case .none, .loading:
                break
            }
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
        // Otherwise the responses would open below the screen, as if nothing had happened.
        .onChange(of: showingReplies) { _, showing in
            guard showing else { return }
            Task {
                await Task.yield()
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                    scrollPosition.scrollTo(id: Self.responsesID, anchor: .top)
                }
            }
        }
        // Clear and Start over both lose the exact words for good, so ask first, in plain words.
        .alert("Clear these words?", isPresented: $isConfirmingClear) {
            Button("Clear", role: .destructive) {
                model.startOver()
                showingTyping = false
                showingReplies = false
            }
            Button("Keep", role: .cancel) {}
        } message: {
            Text("Their exact words and the simpler words will be removed.")
        }
        // A new speed takes effect straight away: read again from the start.
        .onChange(of: readingSpeed) { _, speed in
            if case .simplified(let result, _) = model.paraphrase, model.speaker.isSpeaking(result.simplified) {
                model.speaker.speak(result.simplified, speed: speed)
            }
        }
        .onChange(of: model.isListening) { _, listening in
            let words = hasWords ? " Their words are ready." : ""
            AccessibilityNotification.Announcement(listening ? "Listening" : "Stopped listening.\(words)").post()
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

    /// Make it simpler, or Making it simpler with Stop in the same place. Only while that's the next step.
    @ViewBuilder
    private var bottomBar: some View {
        switch stage {
        case .heard:
            SimplifyButton(model: model)
                .padding(.horizontal, HT.Spacing.screen)
                .padding(.vertical, 12)
                .background(HT.Palette.background)
        case .simplifying:
            HStack(spacing: HT.Spacing.inner) {
                Image(systemName: "list.number")
                    .font(.ht(22, .bold))
                    .foregroundStyle(HT.Palette.accent)
                    .symbolEffect(.pulse, isActive: !reduceMotion)
                    .accessibilityHidden(true)
                Text("Making it simpler…")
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
        case .ready, .listening, .done:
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
                onSpeak: { model.speaker.speak(result.simplified, speed: readingSpeed) },
                onStopSpeaking: { model.speaker.stop() },
                onStartOver: { isConfirmingClear = true }
            )
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        case .unavailable(let message):
            VStack(alignment: .leading, spacing: HT.Spacing.inner) {
                Label(message, systemImage: "info.circle.fill")
                    .font(.ht(19, .semibold, relativeTo: .body))
                Button("Try again") { model.startSimplifying() }
                    .buttonStyle(HTSecondaryButtonStyle())
            }
            .padding(20)
            .background(HT.Palette.warningFill, in: RoundedRectangle(cornerRadius: HT.Radius.card))
        }
    }

    /// Replies wait behind one button, so the simpler words come first.
    private var replyStep: some View {
        VStack(alignment: .leading, spacing: HT.Spacing.inner) {
            Button {
                showingReplies.toggle()
            } label: {
                Label(showingReplies ? "Hide responses" : "Respond", systemImage: "bubble.left.fill")
                    .frame(minHeight: HT.minTouch)
            }
            .buttonStyle(HTSecondaryButtonStyle())
            .accessibilityHint(showingReplies ? "" : "Shows responses the iPhone can say for you.")
            if showingReplies {
                ReplySection(suggested: suggestedReplies, speaker: model.speaker)
                    // A new result starts fresh: nothing typed is kept from the last conversation.
                    .id(currentResult)
                    .transition(.opacity.combined(with: .offset(y: 12)))
            }
        }
    }

    private var currentResult: Simplification? {
        if case .simplified(let result, _) = model.paraphrase { result } else { nil }
    }

    private var suggestedReplies: [String] {
        currentResult.map { ReplyOptions.suggested($0, source: model.transcript) } ?? []
    }

    private var canRead: Bool { usesGlasses || PhoneCameraPicker.isAvailable }

    private var hasMore: Bool { canRead || glassesViewEnabled }

    private var moreSection: some View {
        VStack(alignment: .leading, spacing: HT.Spacing.inner) {
            HTSectionLabel(text: "More")
            // Reading uses the glasses, or else the iPhone camera.
            if canRead {
                ReadPhotoControl(listen: model, glasses: glasses, usesGlasses: usesGlasses)
            }
            if glassesViewEnabled {
                Button {
                    flip(toGlasses: true)
                } label: {
                    Label("Glasses view", systemImage: "eyeglasses")
                        .frame(minHeight: HT.minTouch)
                }
                .buttonStyle(HTSecondaryButtonStyle())
                .accessibilityHint("Shows what a glasses display could show. A simulated concept.")
            }
        }
        .padding(.top, 8)
    }
}

/// Its own view so typing re-renders only the field, not the whole screen.
private struct TranscriptField: View {
    @Bindable var model: ListenModel
    let textScale: Double
    /// Shorter once there's a result, so the simpler words stay in view.
    var isShort = false
    var isFocused: FocusState<Bool>.Binding
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HTSectionLabel(text: "Their exact words", systemImage: "quote.opening")
                Spacer()
                // Once there's a result, Start over on the card does the same.
                if !model.transcript.isEmpty && !isShort {
                    Button(action: onClear) {
                        Label("Clear", systemImage: "xmark.circle.fill")
                            .font(.ht(17, .semibold, relativeTo: .body))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .foregroundStyle(HT.Palette.textMuted)
                    .accessibilityLabel("Clear their exact words")
                }
            }
            // Same height with or without Clear, so the box doesn't jump when the first word appears.
            .frame(minHeight: 44)
            // Filled live by the transcriber; still editable so a carer can correct or type.
            TextField(
                "Their exact words",
                text: $model.transcript,
                prompt: Text("Their words will show here.").foregroundStyle(HT.Palette.textMuted),
                axis: .vertical
            )
                .font(.ht(20 * textScale, relativeTo: .title3))
                .lineSpacing(6)
                .foregroundStyle(HT.Palette.textVerbatim)
                .lineLimit(isShort ? 2...6 : 3...10)
                .focused(isFocused)
                // English autocorrect would "fix" Cebuano words, and predictions add keyboard load time.
                .autocorrectionDisabled()
                .padding(16)
                .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.card))
                .overlay(RoundedRectangle(cornerRadius: HT.Radius.card).stroke(HT.Palette.surfaceBorder))
                // The box is taller than the text, so a tap anywhere in it starts typing.
                .contentShape(RoundedRectangle(cornerRadius: HT.Radius.card))
                .onTapGesture { isFocused.wrappedValue = true }
                .accessibilityLabel("Their exact words")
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
            Label("Make it simpler", systemImage: "list.number")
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
