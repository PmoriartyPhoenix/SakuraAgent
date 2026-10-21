import SwiftUI

extension Notification.Name {
    /// Posted by the SakuraAgent app menu's "Settings…" item (`.commands`
    /// below). `MainChatWindowView` observes this to show the same sheet its
    /// toolbar gear button already opens — there's no separate `Settings`
    /// scene, since Settings here is a sheet tied to the live chat window's
    /// state (it calls back into `ChatRuntimeCoordinator` on save), not a
    /// standalone window.
    static let sakuraAgentShowSettings = Notification.Name("SakuraAgent.ShowSettings")
}

@main
struct SakuraAgentApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(String(localized: "Settings…")) {
                    NotificationCenter.default.post(name: .sakuraAgentShowSettings, object: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
