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
    // Created by the adaptor before this struct's own state, and owns
    // `SearxngServiceController` for the whole app lifetime — see
    // `AppDelegate`'s doc comment for why it lives there instead of here.
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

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
    // Shared with the "search-results" window below, same reasoning as
    // `richContentViewerController` — the keyword graph lives in the main
    // window's inspector, but the detailed result list is a sibling scene.
    @State private var visualSearchStore = VisualSearchStore()
    // Shared with the "homework-scan" window below the same way
    // `equationInputCoordinator` is shared with "equation-pad".
    @State private var homeworkScanCoordinator = HomeworkScanCoordinator()
    // Builds the startup objects on first use; the splash window and the main
    // window must share them (see `AppStartupEnvironment`).
    @State private var startupEnvironmentHolder = AppStartupEnvironmentHolder()

    var body: some Scene {
        let startupEnvironment = startupEnvironmentHolder.environment(searxngService: appDelegate.searxngService)

        // Opens at launch, on its own, before any other window. It opens the
        // main window when the startup checks finish, then closes for good.
        Window(String(localized: "SakuraAgent"), id: AppWindowID.splash) {
            SplashWindowView(startupEnvironment: startupEnvironment)
        }
        // No title bar or window frame: the splash draws its own rounded background.
        .windowStyle(.plain)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.presented)
        // Always start from the splash; never let a remembered "closed" state skip it.
        .restorationBehavior(.disabled)
        // Keep it out of the Window menu so it can't be reopened by hand.
        .commandsRemoved()

        // A single `Window`, not a `WindowGroup`: each main window bootstraps its
        // own ManifoldKit runtime, and a second one fails with "another
        // bootstrap is already running". `openWindow` on a `Window` focuses the
        // existing one instead of creating a duplicate.
        Window(String(localized: "SakuraAgent"), id: AppWindowID.main) {
            ContentView(
                startupEnvironment: startupEnvironment,
                voiceInputCoordinator: voiceInputCoordinator,
                richContentViewerController: richContentViewerController,
                equationInputCoordinator: equationInputCoordinator,
                visualSearchStore: visualSearchStore,
                homeworkScanCoordinator: homeworkScanCoordinator,
                searxngService: appDelegate.searxngService
            )
        }
        // Wide and tall enough to show the whole toolbar and every button without scrolling.
        .defaultSize(width: 1100, height: 780)
        // Not opened at launch; the splash window opens it once startup is done.
        .defaultLaunchBehavior(.suppressed)
        // A main window left open last session must not come back ahead of the splash.
        .restorationBehavior(.disabled)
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

        Window(String(localized: "Scan Homework"), id: "homework-scan") {
            HomeworkScanWindowView(coordinator: homeworkScanCoordinator)
        }
        .defaultSize(width: 860, height: 560)

        // Deliberately no `.windowResizability(.contentSize)` here (unlike
        // "dictation" above) — image grids benefit from being resized larger
        // by the user, so this keeps the default `.automatic` resizability.
        Window(String(localized: "Image Results"), id: "search-media") {
            RichContentViewerWindowView(controller: richContentViewerController)
        }
        .defaultSize(width: 560, height: 440)

        // Web/document search results and the keyword graph's "Open
        // Results Window" button both target this id. Shares
        // `visualSearchStore` with the main window the same way
        // `richContentViewerController` is shared with "search-media".
        Window(String(localized: "Search Results"), id: "search-results") {
            SearchResultsWindowView(store: visualSearchStore)
        }
        .defaultSize(width: 620, height: 520)

        // Each panel (map, links, graph, math) can also open in its own
        // window; all share `visualSearchStore` with the chat window's slide-out.
        Window(SupportPanel.map.title, id: SupportPanel.map.windowID) {
            SupportPanelWindowView(panel: .map, store: visualSearchStore)
        }
        .defaultSize(width: 520, height: 480)

        Window(SupportPanel.links.title, id: SupportPanel.links.windowID) {
            SupportPanelWindowView(panel: .links, store: visualSearchStore)
        }
        .defaultSize(width: 520, height: 480)

        Window(SupportPanel.graph.title, id: SupportPanel.graph.windowID) {
            SupportPanelWindowView(panel: .graph, store: visualSearchStore)
        }
        .defaultSize(width: 520, height: 480)

        Window(SupportPanel.math.title, id: SupportPanel.math.windowID) {
            SupportPanelWindowView(panel: .math, store: visualSearchStore)
        }
        .defaultSize(width: 520, height: 480)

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
