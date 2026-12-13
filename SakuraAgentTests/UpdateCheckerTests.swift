import Testing
import Foundation
@testable import SakuraAgent

struct UpdateCheckerTests {
    private let manifest = RequiredModelManifest(models: [
        ManifestModelEntry(name: "qwen3:8b", required: true),
        ManifestModelEntry(name: "qwen3:4b", required: false),
    ])

    private func makeCommandRunner() -> AllowlistedCommandRunner {
        AllowlistedCommandRunner(
            processRunner: FakeProcessRunner(),
            manifest: manifest,
            locateExecutable: { name in URL(fileURLWithPath: "/usr/local/bin/\(name)") },
            commandEnvironment: { nil }
        )
    }

    @Test func reportsOllamaUpdateAvailableWhenTheRuntimeSaysSo() async throws {
        let checker = UpdateChecker(commandRunner: makeCommandRunner(), manifest: manifest, isOllamaUpdateAvailable: { true })

        let result = try await checker.checkForUpdates()

        #expect(result.ollamaUpdateAvailable)
        #expect(Set(result.modelNamesToRecheck) == ["qwen3:8b", "qwen3:4b"])
    }

    @Test func reportsNoOllamaUpdateByDefault() async throws {
        let checker = UpdateChecker(commandRunner: makeCommandRunner(), manifest: manifest)

        let result = try await checker.checkForUpdates()

        #expect(!result.ollamaUpdateAvailable)
    }
}
