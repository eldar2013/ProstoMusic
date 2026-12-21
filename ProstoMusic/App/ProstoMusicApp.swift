import SwiftUI

@main
struct ProstoMusicApp: App {
    init() {
        // Snapshot the requested appearance once when the app process starts.
        // Views use this applied value until the next full launch.
        let defaults = UserDefaults.standard
        let requestedGlass = defaults.object(forKey: "liquidGlassEnabled") as? Bool ?? true
        defaults.set(requestedGlass, forKey: "liquidGlassApplied")
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(nil)
        }
    }
}
