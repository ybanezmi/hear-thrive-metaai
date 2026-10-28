import SwiftUI

@main
struct HearThriveApp: App {
    /// One glasses connection for the whole app: Settings sets it up, "Read this for me" uses it.
    @State private var glasses = DATGlassesCamera()
    @AppStorage(AppSettings.glassesEnabledKey) private var glassesEnabled = false

    var body: some Scene {
        WindowGroup {
            ListenView()
                .environment(glasses)
                // Meta AI calls back here after registration and permission requests.
                .onOpenURL { glasses.handle($0) }
                .task(id: glassesEnabled) {
                    if glassesEnabled { glasses.activate() } else { glasses.deactivate() }
                }
        }
    }
}
