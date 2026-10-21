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
    // Lives here, not inside `MainChatWindowView`, so the dictation window
    // (a sibling `Window` scene below) can observe the same live
    // recognition session the mic button starts — scenes can't reach into
    // each other's view hierarchy, only share state injected from the App.
    @State private var voiceInputCoordinator = VoiceInputCoordinator(engine: SFSpeechRecognitionEngine())

    var body: some Scene {
        WindowGroup {
            ContentView(voiceInputCoordinator: voiceInputCoordinator)
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(String(localized: "Settings…")) {
                    NotificationCenter.default.post(name: .sakuraAgentShowSettings, object: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }

        Window(String(localized: "Dictation"), id: "dictation") {
            DictationWindowView(coordinator: voiceInputCoordinator)
        }
        .windowResizability(.contentSize)
    }
}
