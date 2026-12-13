import Testing
import Foundation
@testable import SakuraAgent

struct AllowlistedCommandRunnerTests {
    private let manifest = RequiredModelManifest(models: [
        ManifestModelEntry(name: "qwen3:8b", required: true),
        ManifestModelEntry(name: "qwen3:4b", required: false),
    ])

    @Test func rejectsPullForAModelNotInTheManifest() {
        let runner = AllowlistedCommandRunner(
            processRunner: FakeProcessRunner(),
            manifest: manifest,
            locateExecutable: { _ in URL(fileURLWithPath: "/usr/bin/true") }
        )

        #expect(throws: AllowlistedCommandError.modelNotInManifest("not-a-real-model")) {
            try runner.run(.pullModel(name: "not-a-real-model"))
        }
    }

    @Test func allowsPullForARequiredOrOptionalModel() throws {
        let runner = AllowlistedCommandRunner(
            processRunner: FakeProcessRunner(),
            manifest: manifest,
            locateExecutable: { _ in URL(fileURLWithPath: "/usr/bin/true") }
        )

        _ = try runner.run(.pullModel(name: "qwen3:8b"))
        _ = try runner.run(.pullModel(name: "qwen3:4b"))
    }

    @Test func throwsWhenExecutableCannotBeLocated() {
        let runner = AllowlistedCommandRunner(
            processRunner: FakeProcessRunner(),
            manifest: manifest,
            locateExecutable: { _ in nil }
        )

        #expect(throws: AllowlistedCommandError.executableNotFound("ollama")) {
            try runner.run(.pullModel(name: "qwen3:8b"))
        }
    }

    @Test func runsThePullWithTheExactArgumentsAndTheActiveServerEnvironment() async throws {
        let processRunner = FakeProcessRunner()
        let runner = AllowlistedCommandRunner(
            processRunner: processRunner,
            manifest: manifest,
            locateExecutable: { name in URL(fileURLWithPath: "/somewhere/\(name)") },
            commandEnvironment: { ["OLLAMA_HOST": "127.0.0.1:40501"] }
        )

        for await _ in try runner.run(.pullModel(name: "qwen3:8b")) {}

        let invocations = processRunner.invocations
        #expect(invocations.count == 1)
        #expect(invocations[0].arguments == ["pull", "qwen3:8b"])
        #expect(invocations[0].executableURL.lastPathComponent == "ollama")
        #expect(processRunner.lastEnvironment == ["OLLAMA_HOST": "127.0.0.1:40501"])
    }

    @Test func pointsPullsAtTheSavedServerAddress() {
        let environment = AllowlistedCommandRunner.defaultOllamaEnvironment()
        #expect(environment?["OLLAMA_HOST"]?.isEmpty == false)
    }

    @Test func defaultLocateExecutableReturnsNilWhenNotOnDisk() {
        #expect(AllowlistedCommandRunner.defaultLocateExecutable("definitely-not-a-real-binary-xyz") == nil)
    }
}
