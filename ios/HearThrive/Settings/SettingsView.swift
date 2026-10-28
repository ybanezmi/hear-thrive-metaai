import SwiftUI

struct SettingsView: View {
    @AppStorage(AppSettings.offlineModeKey) private var offlineMode = false
    @AppStorage(AppSettings.simplerLanguageKey) private var simplerLanguage: SimplerLanguage = .english
    @Environment(\.dismiss) private var dismiss
    #if DEBUG
    @State private var budget: BudgetStatus?
    #endif

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HT.Spacing.section) {
                    languageCard
                    offlineCard
                    howItWorks
                    #if DEBUG
                    usageRow
                    #endif
                }
                .padding(.horizontal, HT.Spacing.screen)
                .padding(.vertical, 16)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .background(HT.Palette.background.ignoresSafeArea())
            .foregroundStyle(HT.Palette.textPrimary)
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .font(.ht(17, .bold, relativeTo: .body))
                }
            }
        }
    }

    private var languageCard: some View {
        VStack(alignment: .leading, spacing: HT.Spacing.inner) {
            Text("Simpler words in")
                .font(.ht(20, .bold, relativeTo: .title3))
                .accessibilityHidden(true)
            HTSegmentedPicker(label: "Simpler words in", options: SimplerLanguage.allCases, selection: $simplerLanguage, title: \.title)
            Text("The exact words always stay as they were said.")
                .font(.ht(17, relativeTo: .body))
                .foregroundStyle(HT.Palette.textMuted)
            // Apple's on-device model doesn't support Cebuano.
            if offlineMode && simplerLanguage == .bisaya {
                Text("In Offline mode, simpler words are in English.")
                    .font(.ht(17, relativeTo: .body))
                    .padding(14)
                    .background(HT.Palette.warningFill, in: RoundedRectangle(cornerRadius: HT.Radius.control))
            }
        }
        .padding(20)
        .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: HT.Radius.card).stroke(HT.Palette.surfaceBorder))
    }

    private var offlineCard: some View {
        VStack(alignment: .leading, spacing: HT.Spacing.inner) {
            Toggle(isOn: $offlineMode) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Offline mode")
                        .font(.ht(20, .bold, relativeTo: .title3))
                    Text("Uses only this iPhone. Works without internet.")
                        .font(.ht(17, relativeTo: .body))
                        .foregroundStyle(HT.Palette.textMuted)
                }
            }
            .tint(HT.Palette.accent)
            .frame(minHeight: HT.minTouch)

            if offlineMode && !OnDeviceSimplifier.isAvailable {
                Text("Simpler words offline need Apple Intelligence. You can turn it on in the Settings app. Until then, you'll see the exact words.")
                    .font(.ht(17, relativeTo: .body))
                    .padding(14)
                    .background(HT.Palette.warningFill, in: RoundedRectangle(cornerRadius: HT.Radius.control))
            }
        }
        .padding(20)
        .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: HT.Radius.card).stroke(HT.Palette.surfaceBorder))
    }

    /// Says plainly which models do the work in each mode.
    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 10) {
            HTSectionLabel(text: offlineMode ? "Offline: on this iPhone" : "Online: Meta models")
            ForEach(offlineMode ? Self.offlineSteps : Self.onlineSteps, id: \.self) { step in
                Text(step).font(.ht(17, relativeTo: .body))
            }
        }
    }

    private static let onlineSteps = [
        "Speech to text: Meta Muse Voice Transcribe.",
        "Simpler words: Meta Muse Spark.",
        "If the internet drops, HearThrive uses this iPhone instead and says so.",
    ]
    private static let offlineSteps = [
        "Speech to text: Apple speech recognition on this iPhone.",
        "Simpler words: Apple Intelligence on this iPhone.",
    ]

    #if DEBUG
    /// Developer aid: today's estimated Meta spend from the Worker's /budget.
    private var usageRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HTSectionLabel(text: "Meta spend today (debug)")
            if let budget {
                Text("\(budget.spentUsd.formatted(.currency(code: "USD"))) of \(budget.budgetUsd.formatted(.currency(code: "USD")))")
                    .font(.ht(17, .semibold, relativeTo: .body))
            } else {
                Text("Not available.")
                    .font(.ht(17, relativeTo: .body))
                    .foregroundStyle(HT.Palette.textMuted)
            }
        }
        .task {
            budget = try? await BackendClient.fromInfoPlist().budget()
        }
    }
    #endif
}

#Preview {
    SettingsView()
}
