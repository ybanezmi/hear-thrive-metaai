import SwiftUI

/// Forest listening card: one large tap target with a live waveform driven by the real mic level.
struct ListeningCard: View {
    let state: LiveTranscriber.State
    let level: Float
    let action: () -> Void

    private var isListening: Bool { state == .listening }

    var body: some View {
        Button(action: action) {
            VStack(spacing: HT.Spacing.inner) {
                if state == .preparing {
                    ProgressView().tint(HT.Palette.accent).frame(height: 48)
                } else {
                    WaveformBars(level: isListening ? level : 0, isActive: isListening)
                        .frame(height: 48)
                }
                Text(title)
                    .font(.ht(19, .bold, relativeTo: .body))
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(22)
            .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.panel))
            .overlay(
                RoundedRectangle(cornerRadius: HT.Radius.panel)
                    .stroke(isListening ? HT.Palette.accent : HT.Palette.surfaceBorder, lineWidth: isListening ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .foregroundStyle(HT.Palette.textPrimary)
        .disabled(state == .preparing)
        .accessibilityLabel(isListening ? "Stop listening" : "Start listening")
        .accessibilityValue(title)
    }

    private var title: String {
        switch state {
        case .idle: "Tap when someone talks to you"
        case .preparing: "Getting ready…"
        case .listening: "I'm listening. Tap when they finish."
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
