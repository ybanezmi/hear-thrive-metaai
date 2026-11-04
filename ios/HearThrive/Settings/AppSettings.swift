import SwiftUI

/// Light, dark, or whatever the iPhone is set to.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// Set on the window: `preferredColorScheme(nil)` leaves an open sheet stuck on the last choice.
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }
}

/// User settings shared by views (@AppStorage) and models (read at the moment they're needed).
enum AppSettings {
    /// Light or dark look (`AppAppearance`).
    static let appearanceKey = "appearance"

    /// Whose voice reads aloud (`SpeechVoice`).
    static let speechVoiceKey = "speechVoice"

    static var speechVoice: SpeechVoice {
        UserDefaults.standard.string(forKey: speechVoiceKey).flatMap(SpeechVoice.init) ?? .female
    }

    /// Kokoro reads aloud when on (the default); off uses the iPhone's own voice. Kokoro sounds like static on some iPhones.
    static let naturalVoiceKey = "naturalVoice"

    static var naturalVoice: Bool {
        UserDefaults.standard.object(forKey: naturalVoiceKey) as? Bool ?? true
    }

    /// Offline mode: speech to text and simpler words run only on this iPhone, with no Meta models.
    static let offlineModeKey = "offlineMode"

    static var offlineMode: Bool { UserDefaults.standard.bool(forKey: offlineModeKey) }

    /// Meta glasses: off by default. When off, nothing about glasses shows and the SDK doesn't start.
    static let glassesEnabledKey = "glassesEnabled"

    /// Glasses view: a simulated concept of a glasses display. Off by default; adds a button under More on Listen.
    static let glassesViewKey = "glassesView"

    /// How much help: exact words only, key words, or simpler sentences (`HelpLevel`).
    static let helpLevelKey = "helpLevel"

    /// Whether each response section is open. Both start open, and the choice is remembered.
    static let quickResponsesOpenKey = "quickResponsesOpen"
    static let suggestedResponsesOpenKey = "suggestedResponsesOpen"

    /// How fast Read aloud speaks (`ReadingSpeed`).
    static let readingSpeedKey = "readingSpeed"
}
