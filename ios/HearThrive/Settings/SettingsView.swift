import SwiftUI

/// A standard iOS grouped list, in the system's own type and controls.
struct SettingsView: View {
    @AppStorage(AppSettings.offlineModeKey) private var offlineMode = false
    @AppStorage(AppSettings.glassesEnabledKey) private var glassesEnabled = false
    @Environment(DATGlassesCamera.self) private var glasses
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppSettings.glassesViewKey) private var glassesView = false
    @AppStorage(AppSettings.helpLevelKey) private var helpLevel: HelpLevel = .simple
    @AppStorage(AppSettings.readingSpeedKey) private var readingSpeed: ReadingSpeed = .slow
    @AppStorage(AppSettings.appearanceKey) private var appearance: AppAppearance = .system
    @AppStorage(AppSettings.speechVoiceKey) private var speechVoice: SpeechVoice = .female
    @AppStorage(AppSettings.naturalVoiceKey) private var naturalVoice = true
    #if DEBUG
    @State private var budget: BudgetStatus?
    #endif

    var body: some View {
        NavigationStack {
            Form {
                helpSection
                speedSection
                voiceSection
                appearanceSection
                offlineSection
                glassesSection
                glassesViewSection
                howItWorks
                #if DEBUG
                usageSection
                #endif
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    /// How much help Listen gives. Each choice says in one sentence what it does.
    private var helpSection: some View {
        Section("How much help") {
            Picker("How much help", selection: $helpLevel) {
                ForEach(HelpLevel.allCases) { level in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(level.title)
                        Text(level.explanation)
                            .font(.subheadline)
                            .foregroundStyle(HT.Palette.textMuted)
                    }
                    .tag(level)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }

    private var speedSection: some View {
        Section {
            Picker("Reading speed", selection: $readingSpeed) {
                ForEach(ReadingSpeed.allCases) { speed in
                    Text(speed.title).tag(speed)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("Reading speed")
        } footer: {
            Text("How fast Read aloud speaks.")
        }
    }

    private var voiceSection: some View {
        Section {
            Picker("Voice", selection: $speechVoice) {
                ForEach(SpeechVoice.allCases) { voice in
                    Text(voice.title).tag(voice)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Toggle("Natural voice", isOn: $naturalVoice)
        } header: {
            Text("Voice")
        } footer: {
            Text("Who reads aloud and says your responses. If the voice sounds like static, turn off Natural voice to use the iPhone's own voice.")
        }
    }

    private var appearanceSection: some View {
        Section {
            Picker("Appearance", selection: $appearance) {
                ForEach(AppAppearance.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
        } footer: {
            Text("Choose what is easiest to read. Automatic follows your iPhone.")
        }
    }

    private var offlineSection: some View {
        Section {
            Toggle("Offline mode", isOn: $offlineMode)
            if offlineMode && !OnDeviceSimplifier.isAvailable {
                Text("Simpler words offline need Apple Intelligence. You can turn it on in the Settings app. Until then, you'll see the exact words.")
                    .listRowBackground(HT.Palette.warningFill)
            }
        } footer: {
            Text("Uses only this iPhone. Works without internet.")
        }
    }

    /// Connect Meta glasses for "Read text aloud". The switch hides every glasses prompt.
    private var glassesSection: some View {
        Section {
            Toggle("Meta glasses", isOn: $glassesEnabled)
            if glassesEnabled {
                Text(glassesStatusText)
                switch glasses.status {
                case .notConnected:
                    Button("Connect glasses") { Task { await glasses.connect() } }
                case .connected where glasses.cameraAllowed != true:
                    Button("Allow the camera") { Task { await glasses.allowCamera() } }
                case .connected:
                    Button("Disconnect glasses") { Task { await glasses.disconnect() } }
                case .off, .unavailable, .connecting:
                    EmptyView()
                }
            }
        } footer: {
            Text(glassesFooter)
        }
        .task(id: glasses.status) { await glasses.refreshCameraPermission() }
    }

    private var glassesFooter: String {
        guard glassesEnabled else { return "Read signs, menus and letters through your glasses." }
        let privacy = "Photos are sent to Meta Muse Spark to read, and never saved."
        switch glasses.status {
        case .notConnected:
            return "The Meta AI app will open so you can approve HearThrive. \(privacy)"
        case .connected where glasses.cameraAllowed != true:
            return "The Meta AI app will open so you can allow the glasses camera. \(privacy)"
        default:
            return privacy
        }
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

    /// The simulated glasses view. Off means no button for it on Listen.
    private var glassesViewSection: some View {
        Section {
            Toggle("Glasses view", isOn: $glassesView)
        } footer: {
            Text("Adds a button under More on Listen. It shows what a glasses display could show. A simulated concept.")
        }
    }

    /// Says plainly which models do the work in each mode.
    private var howItWorks: some View {
        Section(offlineMode ? "Offline: on this iPhone" : "Online: Meta models") {
            ForEach(offlineMode ? Self.offlineSteps : Self.onlineSteps, id: \.self) { step in
                Text(step)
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
    private var usageSection: some View {
        Section("Meta spend today (debug)") {
            if let budget {
                Text("\(budget.spentUsd.formatted(.currency(code: "USD"))) of \(budget.budgetUsd.formatted(.currency(code: "USD")))")
            } else {
                Text("Not available.")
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
