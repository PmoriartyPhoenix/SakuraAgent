import Testing
import Foundation
@testable import SakuraAgent

struct HomebrewServiceLauncherTests {
    private let manifest = RequiredModelManifest(models: [])

    @Test func throwsWhenHomebrewIsNotInstalled() {
        let commandRunner = AllowlistedCommandRunner(
            processRunner: FakeProcessRunner(),
            manifest: manifest,
            locateExecutable: { _ in nil }
        )
        let launcher = HomebrewServiceLauncher(commandRunner: commandRunner, isHomebrewInstalled: { false })

        #expect(throws: HomebrewServiceLauncherError.homebrewNotInstalled) {
            try launcher.startOllamaService()
        }
    }

    @Test func startsTheOllamaServiceWhenHomebrewIsInstalled() async throws {
        let processRunner = FakeProcessRunner()
        let commandRunner = AllowlistedCommandRunner(
            processRunner: processRunner,
            manifest: manifest,
            locateExecutable: { name in URL(fileURLWithPath: "/opt/homebrew/bin/\(name)") }
        )
        let launcher = HomebrewServiceLauncher(commandRunner: commandRunner, isHomebrewInstalled: { true })

        for await _ in try launcher.startOllamaService() {}

        let invocations = processRunner.invocations
        #expect(invocations.first?.arguments == ["services", "start", "ollama"])
    }
}
