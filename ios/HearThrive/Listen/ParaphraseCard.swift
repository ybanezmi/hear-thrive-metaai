import SwiftUI

/// The paraphrase is always distinct from the verbatim transcript: its own label, icon, layout and color,
/// and a note that it isn't what they said word for word.
struct ParaphraseCard: View {
    let result: Simplification
    let source: SimplificationSource
    let level: HelpLevel
    let textScale: Double
    let isSpeaking: Bool
    let onSpeak: () -> Void
    let onStopSpeaking: () -> Void
    let onStartOver: () -> Void
    var startOverTitle = "Start over"

    var body: some View {
        VStack(alignment: .leading, spacing: HT.Spacing.inner) {
            VStack(alignment: .leading, spacing: 4) {
                HTSectionLabel(
                    text: level == .keywords ? "Key words" : "Simpler words",
                    color: HT.Palette.accent,
                    systemImage: level == .keywords ? "list.bullet" : "list.number"
                )
                Text("Not their exact words. If you're not sure, ask them.")
                    .font(.ht(15, relativeTo: .footnote))
                    .foregroundStyle(HT.Palette.textMuted)
            }
            if level == .keywords {
                FlowChips(items: ParaphrasePresentation.keywords(result), textScale: textScale)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(ParaphrasePresentation.sentences(result.simplified).enumerated()), id: \.offset) { index, sentence in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(index + 1)")
                                .font(.ht(24 * textScale, .extraBold, relativeTo: .title2))
                                .foregroundStyle(HT.Palette.accent)
                                .frame(minWidth: 22 * textScale, alignment: .leading)
                                .accessibilityHidden(true)
                            Text(sentence)
                                .font(.ht(24 * textScale, .semibold, relativeTo: .title2))
                                .lineSpacing(4)
                        }
                    }
                }
            }
            Text(source.label)
                .font(.ht(15, relativeTo: .footnote))
                .foregroundStyle(HT.Palette.textMuted)
            // Same place for Read aloud and Stop, so it's easy to find again.
            Button(action: isSpeaking ? onStopSpeaking : onSpeak) {
                Label {
                    Text(isSpeaking ? "Stop reading" : "Read aloud")
                } icon: {
                    Image(systemName: isSpeaking ? "stop.fill" : "speaker.wave.2.fill")
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .buttonStyle(HTPrimaryButtonStyle(height: HT.minTouch))
            Button(startOverTitle, action: onStartOver)
                .buttonStyle(HTSecondaryButtonStyle())
        }
        .padding(20)
        .background(HT.Palette.paraphraseFill, in: RoundedRectangle(cornerRadius: HT.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: HT.Radius.card).stroke(HT.Palette.accent, lineWidth: 2))
    }
}

/// Wrapping row of large keyword chips.
private struct FlowChips: View {
    let items: [String]
    let textScale: Double

    var body: some View {
        FlowLayout(spacing: 10) {
            ForEach(items, id: \.self) { item in
                Text(item)
                    .font(.ht(22 * textScale, .extraBold, relativeTo: .title3))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].indices.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            let gap = rows[rows.count - 1].indices.isEmpty ? 0 : spacing
            rows[rows.count - 1].indices.append(index)
            rows[rows.count - 1].width += gap + size.width
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}
