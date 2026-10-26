import SwiftUI

struct UnderstandView: View {
    @State private var model = UnderstandModel()
    @AppStorage("helpLevel") private var helpLevel: HelpLevel = .simple
    @AppStorage("textScale") private var textScale = 1.0
    /// Set later by the personal profile; the greeting works without it.
    @AppStorage("preferredName") private var preferredName = ""

    private var greeting: String {
        let name = preferredName.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Hello!" : "Hello, \(name)!"
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HT.Spacing.section) {
                header
                ListeningCard(state: model.transcriber.state, level: model.transcriber.level) {
                    Task { await model.toggleListening() }
                }
                transcriptSection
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

    private var transcriptSection: some View {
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
                .padding(16)
                .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.card))
                .overlay(RoundedRectangle(cornerRadius: HT.Radius.card).stroke(HT.Palette.surfaceBorder))
                .accessibilityLabel("Exact words")
        }
    }

    @ViewBuilder
    private var helpSection: some View {
        switch model.paraphrase {
        case .none:
            simplifyButton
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

    private var simplifyButton: some View {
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

/// The paraphrase is always visually distinct from the verbatim transcript and labelled as such.
private struct ParaphraseCard: View {
    let result: Simplification
    let level: HelpLevel
    let textScale: Double
    let onSpeak: () -> Void
    let onReset: () -> Void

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
            Button(action: onSpeak) {
                Label("Read aloud, slowly", systemImage: "speaker.wave.2.fill")
            }
            .buttonStyle(HTPrimaryButtonStyle(height: HT.minTouch))
            Button("Listen again", action: onReset)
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

#Preview("Light") {
    UnderstandView().preferredColorScheme(.light)
}

#Preview("Dark") {
    UnderstandView().preferredColorScheme(.dark)
}
