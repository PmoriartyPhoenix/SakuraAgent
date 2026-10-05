import SwiftUI

/// Root view: shows `SplashScreenView` while Phase 1's startup checks run,
/// then the (still placeholder) main window once Ollama and the required
/// models are confirmed ready. The main window itself is Phase 8 work; the
/// language toolbar control (Phase 3) is hosted here since this is the
/// first real window SakuraAgent has.
struct ContentView: View {
    @State private var isReady = false
    @State private var titleFadeViewModel = BilingualTitleFadeViewModel()
    private let coordinator: StartupCoordinator
    private let languageController: LanguagePreferenceController

    init() {
        let manifest = (try? RequiredModelManifestLoader.load()) ?? RequiredModelManifest(models: [])
        let processRunner = FoundationProcessRunner()
        let commandRunner = AllowlistedCommandRunner(processRunner: processRunner, manifest: manifest)
        coordinator = StartupCoordinator(
            healthChecker: OllamaServiceHealthChecker(),
            homebrewLauncher: HomebrewServiceLauncher(commandRunner: commandRunner),
            commandRunner: commandRunner,
            manifest: manifest
        )
        languageController = LanguagePreferenceController()
    }

    var body: some View {
        if isReady {
            BilingualTitleFadeView(
                viewModel: titleFadeViewModel,
                resolvedLanguage: languageController.preference.resolvedLanguage
            )
            .padding()
            .toolbar {
                LanguageSelectorView(controller: languageController)
            }
        } else {
            SplashScreenView(coordinator: coordinator, languageController: languageController) {
                isReady = true
            }
        }
    }
}
