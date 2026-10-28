import SwiftUI

/// "Your reply": large buttons that say a reply out loud on the iPhone speaker, for the other person.
/// The chosen reply also shows in large text, so they can read it in a noisy room.
struct ReplySection: View {
    let suggested: [String]
    let speaker: Speaker
    @State private var chosen: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: HT.Spacing.inner) {
            HTSectionLabel(text: "Your reply", color: HT.Palette.accent)
            if let chosen {
                Text(chosen)
                    .font(.ht(34, .extraBold, relativeTo: .largeTitle))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.card))
                    .overlay(RoundedRectangle(cornerRadius: HT.Radius.card).stroke(HT.Palette.accent, lineWidth: 2))
                    .accessibilityLabel("Your reply: \(chosen)")
                    .transition(.opacity)
            }
            // Fixed replies first, in the same places every time.
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(ReplyOptions.fixed, id: \.self) { reply in
                    replyButton(reply)
                }
            }
            ForEach(suggested, id: \.self) { reply in
                replyButton(reply)
            }
            Text("Tap a reply to say it out loud on this iPhone.")
                .font(.ht(15, relativeTo: .footnote))
                .foregroundStyle(HT.Palette.textMuted)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: chosen)
    }

    private func replyButton(_ reply: String) -> some View {
        Button {
            chosen = reply
            // Normal speed: the listener is the other person.
            speaker.speak(reply, speed: .normal, output: .outLoud)
        } label: {
            Text(reply)
                .multilineTextAlignment(.center)
        }
        .buttonStyle(ReplyButtonStyle(isChosen: chosen == reply))
        .accessibilityHint("Says it out loud")
    }
}

private struct ReplyButtonStyle: ButtonStyle {
    let isChosen: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ht(22, .bold, relativeTo: .title3))
            .foregroundStyle(isChosen ? HT.Palette.onAccent : HT.Palette.textPrimary)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: HT.minTouch + 8)
            .background(isChosen ? HT.Palette.accent : HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.control))
            .overlay(RoundedRectangle(cornerRadius: HT.Radius.control).stroke(HT.Palette.accent, lineWidth: 2))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}
