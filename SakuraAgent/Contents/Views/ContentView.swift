import SwiftUI

/// Root view: shows `SplashScreenView` while Phase 1's startup checks run,
/// then the (still placeholder) main window once Ollama and the required
/// models are confirmed ready. The main window itself is Phase 8 work.
struct ContentView: View {
    @State private var isReady = false
    private let coordinator: StartupCoordinator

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
    }

    var body: some View {
        if isReady {
            Text("SakuraAgent")
                .font(.title)
                .padding()
        } else {
            SplashScreenView(coordinator: coordinator) {
                isReady = true
            }
        }
    }
}
