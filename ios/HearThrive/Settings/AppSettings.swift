import Foundation

/// User settings shared by views (@AppStorage) and models (read at the moment they're needed).
enum AppSettings {
    /// Offline mode: speech to text and simpler words run only on this iPhone, with no Meta models.
    static let offlineModeKey = "offlineMode"

    static var offlineMode: Bool { UserDefaults.standard.bool(forKey: offlineModeKey) }

    /// Meta glasses: off by default. When off, nothing about glasses shows and the SDK doesn't start.
    static let glassesEnabledKey = "glassesEnabled"

    /// Glasses view: a simulated concept of a glasses display. Off by default; adds a button under More on Listen.
    static let glassesViewKey = "glassesView"

    /// How much help: exact words only, key words, or simpler sentences (`HelpLevel`).
    static let helpLevelKey = "helpLevel"

    /// Which language replies are offered in (`ReplyLanguage`).
    static let replyLanguageKey = "replyLanguage"

    static var replyLanguage: ReplyLanguage {
        UserDefaults.standard.string(forKey: replyLanguageKey).flatMap(ReplyLanguage.init) ?? .english
    }

    /// Whether each response section is open. Both start open, and the choice is remembered.
    static let quickResponsesOpenKey = "quickResponsesOpen"
    static let suggestedResponsesOpenKey = "suggestedResponsesOpen"

    /// How fast Read aloud speaks (`ReadingSpeed`).
    static let readingSpeedKey = "readingSpeed"
}
