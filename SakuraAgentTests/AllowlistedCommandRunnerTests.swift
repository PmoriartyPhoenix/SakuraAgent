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

        #expect(throws: AllowlistedCommandError.executableNotFound("brew")) {
            try runner.run(.installOllama)
        }
    }

    @Test func runsTheExactArgumentsForEachCommand() async throws {
        let processRunner = FakeProcessRunner()
        let runner = AllowlistedCommandRunner(
            processRunner: processRunner,
            manifest: manifest,
            locateExecutable: { name in URL(fileURLWithPath: "/opt/homebrew/bin/\(name)") }
        )

        for await _ in try runner.run(.startOllamaService) {}

        let invocations = processRunner.invocations
        #expect(invocations.count == 1)
        #expect(invocations[0].arguments == ["services", "start", "ollama"])
        #expect(invocations[0].executableURL.lastPathComponent == "brew")
    }

    @Test func defaultLocateExecutableReturnsNilWhenNotOnDisk() {
        #expect(AllowlistedCommandRunner.defaultLocateExecutable("definitely-not-a-real-binary-xyz") == nil)
    }
}
