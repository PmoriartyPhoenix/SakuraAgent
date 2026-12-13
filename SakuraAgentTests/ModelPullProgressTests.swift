import Testing
import Foundation
@testable import SakuraAgent

struct ModelPullProgressTests {
    private func event(_ json: String) -> ModelPullEvent { ModelPullEvent.parse(json)! }

    @Test func parsesServerEvents() {
        let progress = event(#"{"status":"pulling abc","digest":"sha256:abcdef0123456789","total":1000,"completed":250}"#)
        #expect(progress.digest == "sha256:abcdef0123456789")
        #expect(progress.total == 1000 && progress.completed == 250)
        #expect(event(#"{"error":"model not found"}"#).error == "model not found")
        #expect(ModelPullEvent.parse("not json") == nil)
    }

    @Test func overallProgressCombinesEveryLayersBytes() {
        var tracker = ModelPullProgressTracker()
        #expect(tracker.overallFraction == nil)
        _ = tracker.consume(event(#"{"status":"pulling a","digest":"sha256:aaaa","total":3000,"completed":0}"#))
        let lines = tracker.consume(event(#"{"status":"pulling b","digest":"sha256:bbbb","total":1000,"completed":1000}"#))

        // 1,000 of 4,000 bytes received in total.
        #expect(lines.first?.fraction == 0.25)
        #expect(tracker.overallFraction == 0.25)
    }

    @Test func eachLayerReportsOncePerWholePercent() {
        var tracker = ModelPullProgressTracker()
        let first = tracker.consume(event(#"{"digest":"sha256:aaaa","total":10000,"completed":100}"#))
        let sameWhole = tracker.consume(event(#"{"digest":"sha256:aaaa","total":10000,"completed":120}"#))
        let next = tracker.consume(event(#"{"digest":"sha256:aaaa","total":10000,"completed":200}"#))

        #expect(first.count == 1 && first[0].text.contains("1%"))
        #expect(sameWhole.isEmpty)
        #expect(next.count == 1 && next[0].text.contains("2%"))
    }

    @Test func statusLinesAreShownOnceAndSuccessMeansDone() {
        var tracker = ModelPullProgressTracker()
        #expect(tracker.consume(event(#"{"status":"pulling manifest"}"#)).map(\.text) == ["pulling manifest"])
        #expect(tracker.consume(event(#"{"status":"pulling manifest"}"#)).isEmpty)
        #expect(tracker.consume(event(#"{"status":"success"}"#)).first?.fraction == 1)
    }

    @Test func errorsComeBackAsErrorLines() {
        var tracker = ModelPullProgressTracker()
        let lines = tracker.consume(event(#"{"error":"pull model manifest: file does not exist"}"#))
        #expect(lines.first?.stream == .standardError)
        #expect(lines.first?.text == "pull model manifest: file does not exist")
    }

    @Test func completedBytesNeverExceedTheTotal() {
        var tracker = ModelPullProgressTracker()
        _ = tracker.consume(event(#"{"digest":"sha256:aaaa","total":100,"completed":500}"#))
        #expect(tracker.overallFraction == 1)
    }
}

private struct FakePuller: ModelPulling {
    func pull(modelName: String) -> AsyncStream<ProcessOutputLine> {
        AsyncStream { continuation in
            continuation.yield(ProcessOutputLine(stream: .standardOutput, text: "pulling \(modelName)", fraction: 0.5))
            continuation.finish()
        }
    }
}

struct AllowlistedPullRoutingTests {
    private let manifest = RequiredModelManifest(models: [ManifestModelEntry(name: "qwen3:8b", required: true)])

    @Test func pullsGoThroughThePullerNotTheProgram() async throws {
        let processRunner = FakeProcessRunner()
        let runner = AllowlistedCommandRunner(processRunner: processRunner, manifest: manifest, locateExecutable: { _ in nil }, commandEnvironment: { nil }, modelPuller: FakePuller())

        var lines: [ProcessOutputLine] = []
        for await line in try runner.run(.pullModel(name: "qwen3:8b")) { lines.append(line) }

        #expect(lines.first?.fraction == 0.5)
        #expect(processRunner.invocations.isEmpty)
    }

    @Test func theManifestAndNameChecksStillApplyWithAPuller() {
        let runner = AllowlistedCommandRunner(processRunner: FakeProcessRunner(), manifest: manifest, modelPuller: FakePuller())
        #expect(throws: AllowlistedCommandError.modelNotInManifest("evil")) { try runner.run(.pullModel(name: "evil")) }
        #expect(throws: AllowlistedCommandError.invalidModelName("--flag")) { try runner.run(.pullUserChosenModel(name: "--flag")) }
    }

    @Test func aUserChosenModelNameIsPulledToo() async throws {
        let runner = AllowlistedCommandRunner(processRunner: FakeProcessRunner(), manifest: manifest, modelPuller: FakePuller())
        var count = 0
        for await _ in try runner.run(.pullUserChosenModel(name: "llama3.2-vision:11b")) { count += 1 }
        #expect(count == 1)
    }
}
