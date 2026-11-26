import SwiftUI
import DeclaredAgeRange

/// Root view of the main window. The startup checks run earlier, in the
/// separate splash window (`SplashWindowView`), which opens this window when
/// it finishes. This bootstraps the real ManifoldKit chat runtime and hosts
/// `MainChatWindowView` (plan, Phase 8: "one cohesive app window").
struct ContentView: View {
    @State private var titleFadeViewModel = BilingualTitleFadeViewModel()
    @State private var chatRuntimeCoordinator: ChatRuntimeCoordinator?
    @State private var startupError: Error?
    @State private var declaredAgeRangeProvider = DeclaredAgeRangeProvider()
    @Environment(\.requestAgeRange) private var requestAgeRange
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    private let startupEnvironment: AppStartupEnvironment

    private let coordinator: StartupCoordinator
    private let languageController: LanguagePreferenceController
    private let planProgressController = WebsitePlanProgressController()
    private let floatingChecklistController = FloatingChecklistPanelController()
    private let connectionMonitor: OllamaConnectionMonitor
    private let updateCheckCoordinator: UpdateCheckCoordinator
    private let webSearchSettings = WebSearchSettingsStore()
    private let kanjiGradeLevelStore = KanjiGradeLevelStore()
    let voiceInputCoordinator: VoiceInputCoordinator
    let richContentViewerController: RichContentViewerController
    let equationInputCoordinator: EquationInputCoordinator
    let visualSearchStore: VisualSearchStore
    let homeworkScanCoordinator: HomeworkScanCoordinator
    let searxngService: SearxngServiceController

    init(
        startupEnvironment: AppStartupEnvironment,
        voiceInputCoordinator: VoiceInputCoordinator,
        richContentViewerController: RichContentViewerController,
        equationInputCoordinator: EquationInputCoordinator,
        visualSearchStore: VisualSearchStore,
        homeworkScanCoordinator: HomeworkScanCoordinator,
        searxngService: SearxngServiceController
    ) {
        self.startupEnvironment = startupEnvironment
        self.voiceInputCoordinator = voiceInputCoordinator
        self.richContentViewerController = richContentViewerController
        self.equationInputCoordinator = equationInputCoordinator
        self.visualSearchStore = visualSearchStore
        self.homeworkScanCoordinator = homeworkScanCoordinator
        self.searxngService = searxngService
        coordinator = startupEnvironment.coordinator
        languageController = startupEnvironment.languageController
        connectionMonitor = startupEnvironment.connectionMonitor
        updateCheckCoordinator = startupEnvironment.updateCheckCoordinator
    }

    var body: some View {
        if !startupEnvironment.hasSplashCompleted {
            // This window opened before the splash finished (for example, macOS
            // brought it back). Send the user to the splash and close this one.
            Color.clear
                .onAppear {
                    openWindow(id: AppWindowID.splash)
                    dismissWindow(id: AppWindowID.main)
                }
        } else if let chatRuntimeCoordinator {
            MainChatWindowView(
                coordinator: chatRuntimeCoordinator,
                languageController: languageController,
                planProgressController: planProgressController,
                floatingChecklistController: floatingChecklistController,
                connectionMonitor: connectionMonitor,
                updateCheckCoordinator: updateCheckCoordinator,
                webSearchSettings: webSearchSettings,
                kanjiGradeLevelStore: kanjiGradeLevelStore,
                voiceInputCoordinator: voiceInputCoordinator,
                richContentViewerController: richContentViewerController,
                equationInputCoordinator: equationInputCoordinator,
                declaredAgeRangeProvider: declaredAgeRangeProvider,
                visualSearchStore: visualSearchStore,
                homeworkScanCoordinator: homeworkScanCoordinator,
                startupCoordinator: coordinator,
                searxngService: searxngService
            )
        } else if let startupError {
            VStack(spacing: 8) {
                Text("Couldn't start the chat.")
                Text(startupError.localizedDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
        } else {
            BilingualTitleFadeView(
                viewModel: titleFadeViewModel,
                resolvedLanguage: languageController.preference.resolvedLanguage
            )
            .padding()
            .task {
                await startChatRuntime()
            }
            .task {
                // Non-blocking: the system's own permission sheet for
                // this can take its time, and chat is fully usable
                // without an age range (the safety checker just
                // judges conservatively when it's nil).
                await declaredAgeRangeProvider.requestIfNeeded(using: requestAgeRange)
            }
        }
    }

    /// Restores whichever top-level mode-picker selection ("Auto" or a
    /// concrete mode) was last used; a concrete mode also becomes the
    /// starting mode itself (Auto has no mode of its own until the first
    /// draft is classified, so it starts on General Helper until then).
    private func startChatRuntime() async {
        let lastSelection = LastSelectedModeStore().lastSelection
        let initialMode: AssistantMode
        let initialIsAutoModeEnabled: Bool
        switch lastSelection {
        case .specific(let mode):
            initialMode = mode
            initialIsAutoModeEnabled = false
        case .auto:
            initialMode = .generalHelper
            initialIsAutoModeEnabled = true
        case nil:
            initialMode = .generalHelper
            initialIsAutoModeEnabled = false
        }
        do {
            chatRuntimeCoordinator = try await ChatRuntimeCoordinator.start(
                initialMode: initialMode,
                initialIsAutoModeEnabled: initialIsAutoModeEnabled,
                languageController: languageController,
                richContentViewerController: richContentViewerController,
                visualSearchStore: visualSearchStore,
                webSearchSettings: webSearchSettings,
                searxngService: searxngService,
                kanjiGradeLevelStore: kanjiGradeLevelStore
            )
        } catch {
            startupError = error
        }
    }
}
