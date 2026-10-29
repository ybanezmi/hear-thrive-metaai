import SwiftUI

/// "Your reply": large buttons that say a reply out loud on the iPhone speaker, for the other person.
/// Each button plays and stops its own reply; Read aloud above is separate. The last reply said stays highlighted.
struct ReplySection: View {
    let suggested: [String]
    let speaker: Speaker
    @State private var chosen: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // One column: one reply per row is easier to scan and to hit than a grid.
        VStack(alignment: .leading, spacing: 12) {
            Text("Tap a reply to say it out loud on this iPhone. Tap it again to stop.")
                .font(.ht(17, relativeTo: .body))
                .foregroundStyle(HT.Palette.textMuted)
            // Fixed replies first, in the same places every time.
            ForEach(ReplyOptions.fixed + suggested, id: \.self) { reply in
                replyButton(reply)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: chosen)
    }

    private func replyButton(_ reply: String) -> some View {
        let isPlaying = speaker.isSpeaking(reply)
        return Button {
            if isPlaying {
                speaker.stop()
            } else {
                chosen = reply
                // Normal speed: the listener is the other person.
                speaker.speak(reply, speed: .normal, output: .outLoud)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isPlaying ? "stop.fill" : "speaker.wave.2.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.pulse, isActive: isPlaying && !reduceMotion)
                    .accessibilityHidden(true)
                Text(reply)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(ReplyButtonStyle(isChosen: chosen == reply))
        .accessibilityLabel(isPlaying ? "Stop: \(reply)" : reply)
        .accessibilityHint(isPlaying ? "Stops saying it" : "Says it out loud")
        .accessibilityAddTraits(chosen == reply ? .isSelected : [])
    }
}

private struct ReplyButtonStyle: ButtonStyle {
    let isChosen: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ht(22, .bold, relativeTo: .title3))
            .foregroundStyle(isChosen ? HT.Palette.onAccent : HT.Palette.textPrimary)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: HT.minTouch + 8)
            .background(isChosen ? HT.Palette.accent : HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.control))
            .overlay(RoundedRectangle(cornerRadius: HT.Radius.control).stroke(HT.Palette.accent, lineWidth: 2))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}
