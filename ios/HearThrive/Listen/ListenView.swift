import SwiftUI

struct ListenView: View {
    @State private var model = ListenModel()
    @AppStorage("helpLevel") private var helpLevel: HelpLevel = .simple
    @AppStorage("textScale") private var textScale = 1.0
    /// Set later by the personal profile; the greeting works without it.
    @AppStorage("preferredName") private var preferredName = ""

    private var greeting: String {
        let name = preferredName.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Hello!" : "Hello, \(name)!"
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isTyping: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HT.Spacing.section) {
                header
                ListeningCard(state: model.transcriber.state, level: model.transcriber.level) {
                    Task { await model.toggleListening() }
                }
                TranscriptField(model: model, textScale: textScale, isFocused: $isTyping)
                HelpLevelPicker(selection: $helpLevel)
                if helpLevel != .off {
                    helpSection
                } else {
                    Text("Help is off. You'll see only the exact words.")
                        .font(.ht(19, relativeTo: .body))
                        .foregroundStyle(HT.Palette.textMuted)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 24)
                }
            }
            .padding(.horizontal, HT.Spacing.screen)
            .padding(.vertical, 16)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
            // Tapping anywhere outside the field closes the keyboard. Buttons and the field still get their own taps.
            .contentShape(Rectangle())
            .onTapGesture { isTyping = false }
            .animation(reduceMotion ? nil : .spring(duration: 0.4), value: model.paraphrase)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: helpLevel)
        }
        .background(HT.Palette.background.ignoresSafeArea())
        .foregroundStyle(HT.Palette.textPrimary)
        .sensoryFeedback(.success, trigger: model.paraphrase) { _, new in
            if case .simplified = new { true } else { false }
        }
        .sensoryFeedback(trigger: model.isListening) { _, listening in
            listening ? .start : .stop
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
        }
    }

    @ViewBuilder
    private var helpSection: some View {
        switch model.paraphrase {
        case .none:
            SimplifyButton(model: model)
        case .loading:
            ProgressView {
                Text("Making it simpler…").font(.ht(19, .semibold, relativeTo: .body))
            }
            .tint(HT.Palette.accent)
            .frame(maxWidth: .infinity, minHeight: 64)
        case .simplified(let result):
            ParaphraseCard(
                result: result,
                level: helpLevel,
                textScale: textScale,
                onSpeak: { model.speak(result.simplified) },
                onReset: { model.paraphrase = .none }
            )
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        case .unavailable(let message):
            VStack(alignment: .leading, spacing: HT.Spacing.inner) {
                Label(message, systemImage: "info.circle.fill")
                    .font(.ht(19, .semibold, relativeTo: .body))
                Button("Try again") { Task { await model.simplify() } }
                    .buttonStyle(HTSecondaryButtonStyle())
            }
            .padding(20)
            .background(HT.Palette.warningFill, in: RoundedRectangle(cornerRadius: HT.Radius.card))
        }
    }

}

/// Its own view so typing re-renders only the field, not the whole screen.
private struct TranscriptField: View {
    @Bindable var model: ListenModel
    let textScale: Double
    var isFocused: FocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HTSectionLabel(text: "Exact words")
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
                .focused(isFocused)
                // English autocorrect would "fix" Cebuano words, and predictions add keyboard load time.
                .autocorrectionDisabled()
                .padding(16)
                .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.card))
                .overlay(RoundedRectangle(cornerRadius: HT.Radius.card).stroke(HT.Palette.surfaceBorder))
                .accessibilityLabel("Exact words")
        }
    }
}

/// Its own view so only this button, not the whole screen, re-renders on each keystroke.
private struct SimplifyButton: View {
    let model: ListenModel

    var body: some View {
        Button {
            Task { await model.simplify() }
        } label: {
            Label("Make it simpler", systemImage: "sparkles")
        }
        .buttonStyle(HTPrimaryButtonStyle())
        .disabled(model.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}

/// Off / Key words / Simple. The user decides how much help they get.
private struct HelpLevelPicker: View {
    @Binding var selection: HelpLevel

    var body: some View {
        HStack(spacing: 6) {
            ForEach(HelpLevel.allCases) { level in
                let selected = level == selection
                Button(level.title) { selection = level }
                    .font(.ht(17, .bold, relativeTo: .body))
                    .foregroundStyle(selected ? HT.Palette.onAccent : HT.Palette.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(selected ? HT.Palette.accent : .clear, in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(6)
        .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.control))
        .overlay(RoundedRectangle(cornerRadius: HT.Radius.control).stroke(HT.Palette.surfaceBorder))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("How much help")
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

#Preview("Light") {
    ListenView().preferredColorScheme(.light)
}

#Preview("Dark") {
    ListenView().preferredColorScheme(.dark)
}
