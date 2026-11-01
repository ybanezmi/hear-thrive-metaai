import SwiftUI

@main
struct HearThriveApp: App {
    /// One glasses connection for the whole app: Settings sets it up, "Read text aloud" uses it.
    @State private var glasses = DATGlassesCamera()
    @AppStorage(AppSettings.glassesEnabledKey) private var glassesEnabled = false
    @AppStorage(AppSettings.appearanceKey) private var appearance: AppAppearance = .system

    var body: some Scene {
        WindowGroup {
            ListenView()
                .environment(glasses)
                .tint(HT.Palette.accent)
                .task(id: appearance) {
                    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                    for window in scenes.flatMap(\.windows) {
                        window.overrideUserInterfaceStyle = appearance.interfaceStyle
                    }
                }
                // Meta AI calls back here after registration and permission requests.
                .onOpenURL { glasses.handle($0) }
                .task(id: glassesEnabled) {
                    if glassesEnabled { glasses.activate() } else { glasses.deactivate() }
                }
        }
    }
}
