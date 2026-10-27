import SwiftUI

/// The paraphrase is always visually distinct from the verbatim transcript and labelled as such.
struct ParaphraseCard: View {
    let result: Simplification
    let level: HelpLevel
    let textScale: Double
    let isSpeaking: Bool
    @Binding var readingSpeed: ReadingSpeed
    let onSpeak: () -> Void
    let onStopSpeaking: () -> Void
    let onStartOver: () -> Void

    @State private var isConfirmingStartOver = false

    var body: some View {
        VStack(alignment: .leading, spacing: HT.Spacing.inner) {
            if level == .keywords {
                HTSectionLabel(text: "Key words", color: HT.Palette.accent)
                FlowChips(items: ParaphrasePresentation.keywords(result), textScale: textScale)
            } else {
                HTSectionLabel(text: "Simplified · not exact words", color: HT.Palette.accent)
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
            // Same place for Read aloud and Stop, so it's easy to find again.
            Button(action: isSpeaking ? onStopSpeaking : onSpeak) {
                Label(isSpeaking ? "Stop reading" : "Read aloud", systemImage: isSpeaking ? "stop.fill" : "speaker.wave.2.fill")
            }
            .buttonStyle(HTPrimaryButtonStyle(height: HT.minTouch))
            HTSegmentedPicker(label: "Reading speed", options: ReadingSpeed.allCases, selection: $readingSpeed, title: \.title)
            Button("Start over") { isConfirmingStartOver = true }
                .buttonStyle(HTSecondaryButtonStyle())
                // The exact words can't come back, so ask first, in plain words.
                .alert("Clear these words?", isPresented: $isConfirmingStartOver) {
                    Button("Clear", role: .destructive, action: onStartOver)
                    Button("Keep", role: .cancel) {}
                } message: {
                    Text("The exact words and the simpler words will be removed.")
                }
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
