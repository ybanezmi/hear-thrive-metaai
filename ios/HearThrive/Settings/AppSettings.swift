import Foundation

/// User settings shared by views (@AppStorage) and models (read at the moment they're needed).
enum AppSettings {
    /// Offline mode: speech to text and simpler words run only on this iPhone, with no Meta models.
    static let offlineModeKey = "offlineMode"

    static var offlineMode: Bool { UserDefaults.standard.bool(forKey: offlineModeKey) }

    /// Meta glasses: off by default. When off, nothing about glasses shows and the SDK doesn't start.
    static let glassesEnabledKey = "glassesEnabled"

    /// Glasses view: a simulated concept of an in-lens display over a live camera view, on the Listen screen.
    static let glassesViewKey = "glassesView"
}
