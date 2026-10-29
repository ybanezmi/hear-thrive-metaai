import SwiftUI

/// Forest listening card: one large tap target. A mic when idle, a live waveform while listening.
/// Once there are words, `compact` makes it a smaller "Listen more" row, so the next step stands out.
struct ListeningCard: View {
    let state: LiveTranscriber.State
    let level: Float
    var compact = false
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isListening: Bool { state == .listening }

    var body: some View {
        Button(action: action) {
            if compact && !isBusy {
                compactLabel
            } else {
                fullLabel
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(HT.Palette.textPrimary)
        .disabled(isBusy)
        .accessibilityLabel(title)
        .accessibilityHint(isListening ? "Stops and keeps their words." : "Writes down what they say.")
    }

    private var isBusy: Bool { state == .preparing || state == .finishing }

    private var compactLabel: some View {
        HStack(spacing: HT.Spacing.inner) {
            Image(systemName: "mic.fill")
                .font(.ht(20, .semibold))
                .foregroundStyle(HT.Palette.onAccent)
                .frame(width: 44, height: 44)
                .background(HT.Palette.accent, in: Circle())
                .accessibilityHidden(true)
            Text(title)
                .font(.ht(20, .bold, relativeTo: .title3))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: HT.minTouch + 16)
        .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: HT.Radius.card).stroke(HT.Palette.surfaceBorder))
    }

    private var fullLabel: some View {
            VStack(spacing: 10) {
                indicator
                    .frame(height: 64)
                Text(title)
                    .font(.ht(24, .extraBold, relativeTo: .title2))
                if let hint {
                    Text(hint)
                        .font(.ht(17, .semibold, relativeTo: .body))
                        .foregroundStyle(HT.Palette.textMuted)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 150)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background(HT.Palette.actionFill, in: RoundedRectangle(cornerRadius: HT.Radius.panel))
            .overlay(
                RoundedRectangle(cornerRadius: HT.Radius.panel)
                    .stroke(isListening ? HT.Palette.accent : HT.Palette.surfaceBorder, lineWidth: isListening ? 3 : 1)
            )
    }

    @ViewBuilder
    private var indicator: some View {
        switch state {
        case .preparing, .finishing:
            ProgressView().tint(HT.Palette.accent)
        case .listening:
            WaveformBars(level: level, isActive: true)
        case .idle, .failed:
            Image(systemName: "mic.fill")
                .font(.ht(28, .semibold))
                .symbolEffect(.bounce, value: state == .idle && !reduceMotion)
                .foregroundStyle(HT.Palette.onAccent)
                .frame(width: 64, height: 64)
                .background(HT.Palette.accent, in: Circle())
                .accessibilityHidden(true)
        }
    }

    private var title: String {
        switch state {
        case .idle, .failed: compact ? "Listen more" : "Listen"
        case .preparing: "Getting ready…"
        case .listening: "Stop listening"
        case .finishing: "One moment…"
        }
    }

    private var hint: String? {
        switch state {
        case .idle: "Tap when someone talks to you"
        case .preparing: nil
        case .listening: "Listening. Tap when they finish."
        case .finishing: "Writing down the last words…"
        case .failed(let message): "\(message) Tap to try again."
        }
    }
}

/// Five bars. Height follows the mic level; a gentle wave adds motion unless Reduce Motion is on.
private struct WaveformBars: View {
    let level: Float
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isActive || reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 8) {
                ForEach(0..<5, id: \.self) { index in
                    Capsule()
                        .fill(HT.Palette.accent)
                        .frame(width: 8, height: 44 * height(index: index, time: t))
                }
            }
            .frame(height: 44)
            .animation(.easeOut(duration: 0.12), value: level)
        }
        .accessibilityHidden(true)
    }

    private func height(index: Int, time: TimeInterval) -> CGFloat {
        guard isActive else { return 0.25 }
        let wave = reduceMotion ? 0.5 : (sin(time * 6 + Double(index) * 0.9) + 1) / 2
        return CGFloat(min(1, max(0.2, Double(level) * (0.6 + 0.4 * wave) + 0.15 * wave)))
    }
}
