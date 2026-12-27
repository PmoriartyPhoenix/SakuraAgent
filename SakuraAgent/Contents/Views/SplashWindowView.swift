import SwiftUI

/// The content of the separate splash window that opens when the app
/// launches. When the startup checks finish it opens the main chat window
/// and closes itself; nothing opens it again, so it doesn't reappear until
/// the app is next launched.
struct SplashWindowView: View {
    let startupEnvironment: AppStartupEnvironment

    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        SplashScreenView(
            coordinator: startupEnvironment.coordinator,
            languageController: startupEnvironment.languageController
        ) {
            startupEnvironment.markSplashCompleted()
            openWindow(id: AppWindowID.main)
            dismissWindow(id: AppWindowID.splash)
        }
        .onAppear {
            // macOS can bring the splash scene back (e.g. a Dock click with no
            // windows open); once it has finished it must stay gone this launch.
            if startupEnvironment.hasSplashCompleted {
                openWindow(id: AppWindowID.main)
                dismissWindow(id: AppWindowID.splash)
            }
        }
    }
}

/// Identifiers of the scenes the splash flow switches between.
enum AppWindowID {
    static let splash = "splash"
    static let main = "main"
    static let music = "music"
}
