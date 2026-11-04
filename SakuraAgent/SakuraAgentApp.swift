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
    // Shared with the "search-media" window below the same way
    // `voiceInputCoordinator` is shared with "dictation" — scenes can't
    // reach into each other's view hierarchy, only state injected from here.
    @State private var richContentViewerController = RichContentViewerController()
    // Shared with the "equation-pad" window below the same way
    // `voiceInputCoordinator` is shared with "dictation".
    @State private var equationInputCoordinator = EquationInputCoordinator()

    var body: some Scene {
        WindowGroup {
            ContentView(
                voiceInputCoordinator: voiceInputCoordinator,
                richContentViewerController: richContentViewerController,
                equationInputCoordinator: equationInputCoordinator
            )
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

        Window(String(localized: "Equation Pad"), id: "equation-pad") {
            EquationPadWindowView(coordinator: equationInputCoordinator)
        }
        .windowResizability(.contentSize)

        // Deliberately no `.windowResizability(.contentSize)` here (unlike
        // "dictation" above) — image grids benefit from being resized larger
        // by the user, so this keeps the default `.automatic` resizability.
        Window(String(localized: "Search Results"), id: "search-media") {
            RichContentViewerWindowView(controller: richContentViewerController)
        }
        .defaultSize(width: 560, height: 440)

        // No shared state to thread through here — `DictionaryLookupWindowView`
        // is self-contained (its own `DictionaryLookupStore()`), unlike the
        // dictation/equation-pad windows above.
        Window(String(localized: "Dictionary Lookup"), id: "dictionary-lookup") {
            DictionaryLookupWindowView()
        }
        .defaultSize(width: 440, height: 400)

        // Also self-contained (its own `UserPreferenceMemoryStore()`),
        // same reasoning as "dictionary-lookup" above — nothing here needs
        // to be shared with the live chat window's state.
        Window(String(localized: "Learned Preferences"), id: "user-preference-memory") {
            UserPreferenceMemoryWindowView()
        }
        .defaultSize(width: 480, height: 440)
    }
}
