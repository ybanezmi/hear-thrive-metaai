import SwiftUI

struct UnderstandView: View {
    @State private var model = UnderstandModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    transcriptSection
                    Button {
                        Task { await model.simplify() }
                    } label: {
                        Label("Make it simpler", systemImage: "text.badge.checkmark")
                            .frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .buttonStyle(.borderedProminent)
                    .font(.title2.bold())
                    .disabled(model.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.paraphrase == .loading)

                    paraphraseSection
                }
                .padding()
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Understand")
        }
    }

    private var transcriptSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("What they said (exact words)", systemImage: "quote.opening")
                .font(.headline)
            TextEditor(text: $model.transcript)
                .font(.title3)
                .frame(minHeight: 140)
                .padding(8)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.4)))
                .accessibilityLabel("Exact words")
        }
    }

    @ViewBuilder
    private var paraphraseSection: some View {
        switch model.paraphrase {
        case .none:
            EmptyView()
        case .loading:
            ProgressView("Simplifying…")
                .font(.title3)
                .frame(maxWidth: .infinity)
        case .simplified(let result):
            ParaphraseCard(result: result) { model.speak(result.simplified) }
        case .unavailable(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.title3)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.yellow.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

/// The paraphrase is always styled differently from the verbatim transcript and labelled as a simplification.
private struct ParaphraseCard: View {
    let result: Simplification
    let onSpeak: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Simplified (not exact words)", systemImage: "sparkles")
                .font(.headline)
                .foregroundStyle(.indigo)
            Text(result.simplified)
                .font(.title2)
            if !result.keyPoints.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(result.keyPoints, id: \.self) { point in
                        Label(point, systemImage: "circle.fill")
                            .labelStyle(BulletLabelStyle())
                            .font(.title3)
                    }
                }
            }
            Button(action: onSpeak) {
                Label("Read aloud", systemImage: "speaker.wave.2.fill")
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.bordered)
            .font(.title3.bold())
        }
        .padding()
        .background(.indigo.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.indigo.opacity(0.5), style: StrokeStyle(lineWidth: 2, dash: [8, 4])))
    }
}

private struct BulletLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            configuration.icon.font(.system(size: 8)).foregroundStyle(.indigo)
            configuration.title
        }
    }
}

#Preview {
    UnderstandView()
}
