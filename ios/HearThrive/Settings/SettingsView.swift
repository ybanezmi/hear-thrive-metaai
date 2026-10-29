import SwiftUI

struct SettingsView: View {
    @AppStorage(AppSettings.offlineModeKey) private var offlineMode = false
    @AppStorage(AppSettings.glassesEnabledKey) private var glassesEnabled = false
    @Environment(DATGlassesCamera.self) private var glasses
    @Environment(\.dismiss) private var dismiss
    #if DEBUG
    @State private var budget: BudgetStatus?
    @AppStorage(AppSettings.lensSimulatorKey) private var lensSimulator = false
    #endif

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HT.Spacing.section) {
                    offlineCard
                    glassesCard
                    howItWorks
                    #if DEBUG
                    lensSimulatorCard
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

    /// Connect Meta glasses for "Read this for me". The switch hides every glasses prompt.
    private var glassesCard: some View {
        VStack(alignment: .leading, spacing: HT.Spacing.inner) {
            Toggle(isOn: $glassesEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Meta glasses")
                        .font(.ht(20, .bold, relativeTo: .title3))
                    Text("Read signs, menus and letters through your glasses.")
                        .font(.ht(17, relativeTo: .body))
                        .foregroundStyle(HT.Palette.textMuted)
                }
            }
            .tint(HT.Palette.accent)
            .frame(minHeight: HT.minTouch)

            if glassesEnabled {
                Text(glassesStatusText)
                    .font(.ht(17, .semibold, relativeTo: .body))
                switch glasses.status {
                case .notConnected:
                    Button("Connect glasses") { Task { await glasses.connect() } }
                        .buttonStyle(HTPrimaryButtonStyle(height: HT.minTouch))
                    Text("The Meta AI app will open so you can approve HearThrive.")
                        .font(.ht(17, relativeTo: .body))
                        .foregroundStyle(HT.Palette.textMuted)
                case .connected where glasses.cameraAllowed != true:
                    Button("Allow the camera") { Task { await glasses.allowCamera() } }
                        .buttonStyle(HTPrimaryButtonStyle(height: HT.minTouch))
                    Text("The Meta AI app will open so you can allow the glasses camera.")
                        .font(.ht(17, relativeTo: .body))
                        .foregroundStyle(HT.Palette.textMuted)
                case .connected:
                    Button("Disconnect glasses") { Task { await glasses.disconnect() } }
                        .buttonStyle(HTSecondaryButtonStyle())
                case .off, .unavailable, .connecting:
                    EmptyView()
                }
                Text("Photos are sent to Meta Muse Spark to read, and never saved.")
                    .font(.ht(17, relativeTo: .body))
                    .foregroundStyle(HT.Palette.textMuted)
            }
        }
        .padding(20)
        .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: HT.Radius.card).stroke(HT.Palette.surfaceBorder))
        .task(id: glasses.status) { await glasses.refreshCameraPermission() }
    }

    private var glassesStatusText: String {
        switch glasses.status {
        case .off, .connecting: "Connecting…"
        case .unavailable: "Glasses aren't available. Check that the Meta AI app is installed and Developer Mode is on."
        case .notConnected: "Not connected yet."
        case .connected where !glasses.glassesFound:
            "Connected, but your glasses aren't nearby. Open them, and check the Meta AI app shows them connected."
        case .connected: glasses.cameraAllowed == true ? "Connected. Ready to read." : "Connected. The camera isn't allowed yet."
        }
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
    /// Developer aid: in-lens display preview with simulated display glasses. Turn off before using real glasses.
    private var lensSimulatorCard: some View {
        Toggle(isOn: $lensSimulator) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Simulated display glasses")
                    .font(.ht(20, .bold, relativeTo: .title3))
                Text("Debug only. Shows a preview of the glasses display on the Listen screen. Real glasses can’t be used while it’s on, so Read this for me uses the iPhone camera.")
                    .font(.ht(17, relativeTo: .body))
                    .foregroundStyle(HT.Palette.textMuted)
            }
        }
        .tint(HT.Palette.accent)
        .frame(minHeight: HT.minTouch)
        .padding(20)
        .background(HT.Palette.surface, in: RoundedRectangle(cornerRadius: HT.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: HT.Radius.card).stroke(HT.Palette.surfaceBorder))
    }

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
        .environment(DATGlassesCamera())
}
