import Testing
import Foundation
@testable import SakuraAgent

struct UpdateCheckerTests {
    private let manifest = RequiredModelManifest(models: [
        ManifestModelEntry(name: "qwen3:8b", required: true),
        ManifestModelEntry(name: "qwen3:4b", required: false),
    ])

    @Test func reportsOllamaUpdateAvailableWhenOutdatedListsIt() async throws {
        let processRunner = ScriptedProcessRunner { arguments in
            arguments == ["outdated", "ollama"] ? ["ollama (0.1.0) < 0.2.0"] : []
        }
        let commandRunner = AllowlistedCommandRunner(
            processRunner: processRunner,
            manifest: manifest,
            locateExecutable: { name in URL(fileURLWithPath: "/opt/homebrew/bin/\(name)") }
        )
        let checker = UpdateChecker(commandRunner: commandRunner, manifest: manifest, isHomebrewInstalled: { true })

        let result = try await checker.checkForUpdates()

        #expect(result.ollamaUpdateAvailable)
        #expect(Set(result.modelNamesToRecheck) == ["qwen3:8b", "qwen3:4b"])
    }

    @Test func reportsNoUpdateWhenOutdatedIsEmpty() async throws {
        let processRunner = ScriptedProcessRunner { _ in [] }
        let commandRunner = AllowlistedCommandRunner(
            processRunner: processRunner,
            manifest: manifest,
            locateExecutable: { name in URL(fileURLWithPath: "/opt/homebrew/bin/\(name)") }
        )
        let checker = UpdateChecker(commandRunner: commandRunner, manifest: manifest, isHomebrewInstalled: { true })

        let result = try await checker.checkForUpdates()

        #expect(!result.ollamaUpdateAvailable)
    }

    @Test func throwsWhenHomebrewIsNotInstalled() async {
        let commandRunner = AllowlistedCommandRunner(
            processRunner: FakeProcessRunner(),
            manifest: manifest,
            locateExecutable: { _ in nil }
        )
        let checker = UpdateChecker(commandRunner: commandRunner, manifest: manifest, isHomebrewInstalled: { false })

        await #expect(throws: UpdateCheckerError.homebrewNotInstalled) {
            try await checker.checkForUpdates()
        }
    }

    @Test func refreshesHomebrewMetadataBeforeCheckingOutdated() async throws {
        let processRunner = ScriptedProcessRunner { _ in [] }
        let commandRunner = AllowlistedCommandRunner(
            processRunner: processRunner,
            manifest: manifest,
            locateExecutable: { name in URL(fileURLWithPath: "/opt/homebrew/bin/\(name)") }
        )
        let checker = UpdateChecker(commandRunner: commandRunner, manifest: manifest, isHomebrewInstalled: { true })

        _ = try await checker.checkForUpdates()

        let invocations = processRunner.invocations
        #expect(invocations == [["update"], ["outdated", "ollama"]])
    }
}
