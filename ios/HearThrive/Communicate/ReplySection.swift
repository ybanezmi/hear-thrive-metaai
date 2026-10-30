import SwiftUI

/// Responses: large buttons that say a response out loud on the iPhone speaker, for the other person.
/// Tap to play, tap again to stop; starting another stops the one before (`Speaker.speak` does that).
struct ReplySection: View {
    let suggested: [String]
    let speaker: Speaker
    @AppStorage(AppSettings.replyLanguageKey) private var language: ReplyLanguage = .english
    @State private var typed = ""
    @State private var showingTyping = false

    private var typedResponse: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        // One column: one response per row is easier to scan and to hit than a grid.
        VStack(alignment: .leading, spacing: 12) {
            Text("Tap a response to say it out loud. Tap again to stop.")
                .font(.ht(17, relativeTo: .body))
                .foregroundStyle(HT.Palette.textMuted)
            // First, so someone who finds typing easier doesn't have to scroll past everything else.
            Button {
                showingTyping = true
            } label: {
                Label("Type your own response", systemImage: "keyboard")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(TypeResponseButtonStyle())
            if !typedResponse.isEmpty {
                ReplyButton(reply: typedResponse, speaker: speaker)
            }
            HTSectionLabel(text: "Quick responses", systemImage: "hand.tap.fill")
                .padding(.top, 12)
            // Always the same replies, in the same places, so they're found by habit.
            ForEach(ReplyOptions.quick(in: language), id: \.self) { reply in
                ReplyButton(reply: reply, speaker: speaker)
            }
            if !suggested.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HTSectionLabel(text: "Suggested responses", systemImage: "text.bubble.fill")
                    Text("Ideas from this conversation.")
                        .font(.ht(15, relativeTo: .footnote))
                        .foregroundStyle(HT.Palette.textMuted)
                }
                .padding(.top, 12)
                ForEach(suggested, id: \.self) { reply in
                    ReplyButton(reply: reply, speaker: speaker)
                }
            }
        }
        .sheet(isPresented: $showingTyping) {
            TypeResponseSheet(text: $typed, speaker: speaker)
        }
    }
}

/// One response. While it plays it changes in three ways, so color isn't the only sign:
/// filled, a stop icon, and the word Stop.
private struct ReplyButton: View {
    let reply: String
    let speaker: Speaker

    var body: some View {
        let isPlaying = speaker.isSpeaking(reply)
        Button {
            if isPlaying {
                speaker.stop()
            } else {
                // Normal speed: the listener is the other person.
                speaker.speak(reply, speed: .normal, output: .outLoud)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isPlaying ? "stop.fill" : "speaker.wave.2.fill")
                    .accessibilityHidden(true)
                Text(reply)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // Space kept even when hidden, so text doesn't re-wrap and rows don't jump as playback starts.
                Text("Stop")
                    .font(.ht(17, .bold, relativeTo: .body))
                    .opacity(isPlaying ? 1 : 0)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(ReplyButtonStyle(isPlaying: isPlaying))
        .accessibilityLabel(reply)
        .accessibilityValue(isPlaying ? "Playing" : "")
        .accessibilityHint(isPlaying ? "Stops saying it." : "Says it out loud.")
    }
}

/// Type a response, change it as often as needed, and have the iPhone say it.
private struct TypeResponseSheet: View {
    @Binding var text: String
    let speaker: Speaker
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isPlaying: Bool { !trimmed.isEmpty && speaker.isSpeaking(trimmed) }

    var body: some View {
        NavigationStack {
            VStack(spacing: HT.Spacing.inner) {
                TextField(
                    "Your response",
                    text: $text,
                    prompt: Text("Type what you want to say.").foregroundStyle(HT.Palette.textMuted),
                    axis: .vertical
                )
                .font(.ht(24, .semibold, relativeTo: .title2))
                .lineLimit(4...10)
                .focused($isFocused)
                // English autocorrect would "fix" Cebuano words.
                .autocorrectionDisabled()
                .padding(16)
                .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.card))
                .overlay(RoundedRectangle(cornerRadius: HT.Radius.card).stroke(HT.Palette.accent, lineWidth: 2))
                Button {
                    if isPlaying {
                        speaker.stop()
                    } else {
                        speaker.speak(trimmed, speed: .normal, output: .outLoud)
                    }
                } label: {
                    Label(isPlaying ? "Stop" : "Say it out loud", systemImage: isPlaying ? "stop.fill" : "speaker.wave.2.fill")
                }
                .buttonStyle(HTPrimaryButtonStyle())
                .disabled(trimmed.isEmpty)
                .opacity(trimmed.isEmpty ? 0.5 : 1)
                Spacer(minLength: 0)
            }
            .padding(HT.Spacing.screen)
            .background(HT.Palette.background.ignoresSafeArea())
            .foregroundStyle(HT.Palette.textPrimary)
            .navigationTitle("Your response")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear") {
                        speaker.stop()
                        text = ""
                        isFocused = true
                    }
                    .font(.ht(17, .bold, relativeTo: .body))
                    .disabled(text.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .font(.ht(17, .bold, relativeTo: .body))
                }
            }
        }
        .onAppear { isFocused = true }
        // Editing means the words playing are no longer the words on screen.
        .onChange(of: text) { old, _ in
            if speaker.isSpeaking(old.trimmingCharacters(in: .whitespacesAndNewlines)) { speaker.stop() }
        }
    }
}

private struct ReplyButtonStyle: ButtonStyle {
    let isPlaying: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ht(22, .bold, relativeTo: .title3))
            .foregroundStyle(isPlaying ? HT.Palette.onAccent : HT.Palette.textPrimary)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: HT.minTouch + 8)
            .background(isPlaying ? HT.Palette.accent : HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.control))
            .overlay(RoundedRectangle(cornerRadius: HT.Radius.control).stroke(HT.Palette.accent, lineWidth: 2))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// Stands out from the responses, because it's a different kind of action: it opens a place to type.
private struct TypeResponseButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ht(22, .extraBold, relativeTo: .title3))
            .foregroundStyle(HT.Palette.textPrimary)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: HT.minTouch + 8)
            .background(HT.Palette.actionFill, in: RoundedRectangle(cornerRadius: HT.Radius.control))
            .overlay(RoundedRectangle(cornerRadius: HT.Radius.control).stroke(HT.Palette.accent, lineWidth: 3))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}
