import Foundation

/// The startup objects shared by the splash window and the main chat window.
/// They live here (created once per app launch) instead of inside
/// `ContentView`, because the splash is its own window scene and the main
/// window opens only after it finishes — both must see the same
/// `StartupCoordinator`.
@MainActor
final class AppStartupEnvironment {
    let coordinator: StartupCoordinator
    let languageController: LanguagePreferenceController
    let connectionMonitor: OllamaConnectionMonitor
    let updateCheckCoordinator: UpdateCheckCoordinator

    /// `true` once the splash has finished this launch. The splash window
    /// checks it so it never shows again until the app is next launched
    /// (for example if macOS reopens it on a Dock click).
    private(set) var hasSplashCompleted = false

    init(searxngService: SearxngServiceController, ollamaRuntime: any OllamaRuntimeManaging) {
        let manifest = (try? RequiredModelManifestLoader.load()) ?? RequiredModelManifest(models: [])
        let processRunner = FoundationProcessRunner()
        let commandRunner = AllowlistedCommandRunner(processRunner: processRunner, manifest: manifest, modelPuller: OllamaAPIModelPuller())
        let runtimeUpdater = RuntimeDependencyUpdater()
        // Compares installed models with the registry by digest, so only changed models are offered.
        let updateChecker = UpdateChecker(
            commandRunner: commandRunner,
            manifest: manifest,
            isOllamaUpdateAvailable: { await ollamaRuntime.isUpdateAvailable() },
            modelVersionChecker: ModelVersionChecker()
        )
        coordinator = StartupCoordinator(
            healthChecker: OllamaServiceHealthChecker(),
            ollamaRuntime: ollamaRuntime,
            commandRunner: commandRunner,
            manifest: manifest,
            searxngService: searxngService,
            runtimeUpdater: runtimeUpdater,
            updateChecker: updateChecker
        )
        // The app's own visible text follows this controller's language through `AppLanguage.shared`.
        languageController = LanguagePreferenceController(appLanguage: .shared)
        connectionMonitor = OllamaConnectionMonitor(ollamaRuntime: ollamaRuntime)
        updateCheckCoordinator = UpdateCheckCoordinator(
            updateChecker: updateChecker,
            commandRunner: commandRunner,
            ollamaRuntime: ollamaRuntime,
            manifest: manifest,
            runtimeUpdater: runtimeUpdater,
            restartSearchEngine: { await searxngService.restart() }
        )
    }

    /// Called by the splash when its checks are done and it is closing.
    func markSplashCompleted() {
        hasSplashCompleted = true
    }
}

/// Builds the `AppStartupEnvironment` on first use. The app struct can't
/// build it in a property initializer because the search service it needs
/// comes from the app delegate, which isn't available until `body` runs.
@MainActor
final class AppStartupEnvironmentHolder {
    private var environment: AppStartupEnvironment?

    func environment(searxngService: SearxngServiceController, ollamaRuntime: any OllamaRuntimeManaging) -> AppStartupEnvironment {
        if let environment { return environment }
        let created = AppStartupEnvironment(searxngService: searxngService, ollamaRuntime: ollamaRuntime)
        environment = created
        return created
    }
}
