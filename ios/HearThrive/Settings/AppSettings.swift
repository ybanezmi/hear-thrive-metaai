import Foundation

/// User settings shared by views (@AppStorage) and models (read at the moment they're needed).
enum AppSettings {
    /// Offline mode: speech to text and simpler words run only on this iPhone, with no Meta models.
    static let offlineModeKey = "offlineMode"

    static var offlineMode: Bool { UserDefaults.standard.bool(forKey: offlineModeKey) }

    /// Meta glasses: off by default. When off, nothing about glasses shows and the SDK doesn't start.
    static let glassesEnabledKey = "glassesEnabled"

    static let simplerLanguageKey = "simplerLanguage"

    static var simplerLanguage: SimplerLanguage {
        UserDefaults.standard.string(forKey: simplerLanguageKey).flatMap(SimplerLanguage.init) ?? .english
    }
}

/// The language Muse Spark writes the simpler words in. The exact words stay as spoken.
enum SimplerLanguage: String, CaseIterable, Identifiable {
    // Raw values are stored in AppStorage and sent to the Worker as-is.
    case english, bisaya

    var id: Self { self }

    var title: String {
        switch self {
        case .english: "English"
        case .bisaya: "Bisaya"
        }
    }
}
