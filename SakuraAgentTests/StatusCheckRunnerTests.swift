import Foundation
import Testing
@testable import SakuraAgent

/// A probe whose answers are fixed, so every status outcome is reachable.
private struct FakeStatusCheckProbe: StatusCheckProbing {
    var installed: [String]? = ["qwen3:8b", "qwen3:4b"]
    var loaded: [String]? = ["qwen3:8b"]
    var cloudResults: [ConnectorService: Result<Int, Error>] = [:]
    var internetUp = true
    var searchUp = true

    func installedLocalModels() async -> [String]? { installed }
    func loadedLocalModels() async -> [String]? { loaded }
    func cloudModelCount(for service: ConnectorService) async throws -> Int {
        try (cloudResults[service] ?? .success(3)).get()
    }
    func isInternetReachable() async -> Bool { internetUp }
    func searchEngineResponds() async -> Bool { searchUp }
}

struct StatusCheckRunnerTests {
    private func run(
        _ probe: FakeStatusCheckProbe,
        busy: Bool = false,
        cloud: [ConnectorService] = [],
        searchAllowed: Bool = true
    ) async -> [StatusCheckStep] {
        await StatusCheckRunner(probe: probe).run(isChatBusy: busy, cloudServices: cloud, isWebSearchAllowedInMode: searchAllowed) { _ in }
    }

    private func step(_ steps: [StatusCheckStep], containing titlePart: String) -> StatusCheckStep? {
        steps.first { $0.title.contains(titlePart) }
    }

    @Test func everythingHealthyReportsAllOk() async {
        let steps = await run(FakeStatusCheckProbe())
        #expect(steps.allSatisfy { $0.outcome == .ok })
        #expect(StatusCheckRunner.summary(of: steps).outcome == .ok)
        // Activity, server, installed, loaded, "no cloud", internet, search.
        #expect(steps.count == 7)
    }

    @Test func aBusyChatModelIsAWarning() async {
        let steps = await run(FakeStatusCheckProbe(), busy: true)
        #expect(step(steps, containing: "activity")?.outcome == .warning)
        #expect(StatusCheckRunner.summary(of: steps).outcome == .warning)
    }

    @Test func unreachableOllamaFailsAndSkipsTheModelSteps() async {
        let steps = await run(FakeStatusCheckProbe(installed: nil, loaded: nil))
        #expect(step(steps, containing: "Ollama")?.outcome == .failed)
        #expect(step(steps, containing: "installed") == nil)
        #expect(step(steps, containing: "in memory") == nil)
    }

    @Test func noModelsLoadedIsNotAnError() async {
        let steps = await run(FakeStatusCheckProbe(loaded: []))
        #expect(step(steps, containing: "in memory")?.outcome == .ok)
    }

    @Test func noInstalledModelsFails() async {
        let steps = await run(FakeStatusCheckProbe(installed: []))
        #expect(step(steps, containing: "installed")?.outcome == .failed)
    }

    @Test func aReachableCloudServiceIsOkAndBadged() async {
        let steps = await run(FakeStatusCheckProbe(), cloud: [.anthropic])
        let cloudStep = step(steps, containing: "Anthropic")
        #expect(cloudStep?.outcome == .ok)
        #expect(cloudStep?.service == .anthropic)
        #expect(step(steps, containing: "Cloud models") == nil)
    }

    @Test func cloudFailuresAreToldApart() async {
        let probe = FakeStatusCheckProbe(cloudResults: [
            .anthropic: .failure(URLError(.notConnectedToInternet)),
            .openAI: .failure(CloudChatError.requestFailed(statusCode: 401, message: "bad key")),
            .gemini: .failure(CloudChatError.requestFailed(statusCode: 429, message: "slow down")),
            .kimi: .failure(CloudChatError.requestFailed(statusCode: 529, message: "overloaded")),
        ])
        let steps = await run(probe, cloud: [.anthropic, .openAI, .gemini, .kimi])

        // No connectivity and a rejected key are failures; busy providers are only warnings.
        #expect(step(steps, containing: "Anthropic")?.outcome == .failed)
        #expect(step(steps, containing: "Anthropic")?.detail.contains("Can't connect") == true)
        #expect(step(steps, containing: "OpenAI")?.outcome == .failed)
        #expect(step(steps, containing: "OpenAI")?.detail.contains("key was rejected") == true)
        #expect(step(steps, containing: "Gemini")?.outcome == .warning)
        #expect(step(steps, containing: "Gemini")?.detail.contains("rate-limiting") == true)
        #expect(step(steps, containing: "Kimi")?.outcome == .warning)
        #expect(step(steps, containing: "Kimi")?.detail.contains("overloaded") == true)
    }

    @Test func otherCloudErrorsStayFailures() async {
        let probe = FakeStatusCheckProbe(cloudResults: [
            .anthropic: .failure(CloudChatError.requestFailed(statusCode: 500, message: "")),
            .openAI: .failure(CloudChatError.requestFailed(statusCode: 0, message: "")),
            .gemini: .failure(CloudChatError.unreadableResponse),
        ])
        let steps = await run(probe, cloud: [.anthropic, .openAI, .gemini])
        #expect(step(steps, containing: "Anthropic")?.detail.contains("HTTP 500") == true)
        #expect(step(steps, containing: "OpenAI")?.detail.contains("Can't connect") == true)
        #expect(step(steps, containing: "Gemini")?.detail.contains("couldn't be read") == true)
        #expect(steps.filter { $0.service.isCloud }.allSatisfy { $0.outcome == .failed })
    }

    @Test func offlineFailsTheInternetStep() async {
        let steps = await run(FakeStatusCheckProbe(internetUp: false))
        #expect(step(steps, containing: "Internet")?.outcome == .failed)
        #expect(StatusCheckRunner.summary(of: steps).outcome == .failed)
    }

    @Test func webSearchStatesAreTold() async {
        let down = await run(FakeStatusCheckProbe(searchUp: false))
        #expect(step(down, containing: "Web search")?.outcome == .failed)

        let off = await run(FakeStatusCheckProbe(), searchAllowed: false)
        #expect(step(off, containing: "Web search")?.outcome == .warning)
        #expect(step(off, containing: "Web search")?.detail.contains("switched off") == true)
    }

    @Test func eachStepIsReportedInOrderAsItFinishes() async {
        let collector = StepCollector()
        let steps = await StatusCheckRunner(probe: FakeStatusCheckProbe()).run(
            isChatBusy: false, cloudServices: [.openAI], isWebSearchAllowedInMode: true
        ) { await collector.add($0) }
        #expect(await collector.steps == steps)
        #expect(Set(steps.map(\.id)).count == steps.count)
    }

    @Test func summaryCountsFailuresBeforeWarnings() {
        let steps = [
            StatusCheckStep(title: "a", outcome: .warning, detail: ""),
            StatusCheckStep(title: "b", outcome: .failed, detail: ""),
            StatusCheckStep(title: "c", outcome: .ok, detail: ""),
        ]
        let summary = StatusCheckRunner.summary(of: steps)
        #expect(summary.outcome == .failed)
        #expect(summary.text.contains("1 of 3"))
        #expect(steps[1].line == "✗ ")
    }

    @Test func statusCheckTriggerIsABuiltInAndMatchesItsPhrases() {
        #expect(ChatTrigger.builtIns.contains(ChatTrigger.statusCheck))
        #expect(ChatTrigger.statusCheck.kind == .statusCheck)
        for phrase in ["status check", "Run a Status Check", "ステータス確認"] {
            guard case .lastResponse(let trigger)? = ChatTriggerDetector.match(phrase, triggers: ChatTrigger.builtIns) else {
                Issue.record("\(phrase) did not match")
                continue
            }
            #expect(trigger.kind == .statusCheck)
        }
        // The runner never answers a status check from the dictionary or a model.
        #expect(ChatTrigger.statusCheck.isBuiltIn)
    }

    @Test func statusCheckResultsIsItsOwnTriggerAndTheOldPhraseStillRunsACheck() {
        #expect(ChatTrigger.builtIns.contains(ChatTrigger.statusCheckResults))
        for phrase in ["status check results", "Show Status Check Results", "状態確認の結果"] {
            guard case .lastResponse(let trigger)? = ChatTriggerDetector.match(phrase, triggers: ChatTrigger.builtIns) else {
                Issue.record("\(phrase) did not match")
                continue
            }
            #expect(trigger.kind == .statusCheckResults)
        }
        guard case .lastResponse(let plain)? = ChatTriggerDetector.match("status check", triggers: ChatTrigger.builtIns) else {
            Issue.record("plain phrase did not match")
            return
        }
        #expect(plain.kind == .statusCheck)
    }

    @Test func parsesOllamaModelListsAndRejectsGarbage() {
        let tags = Data(#"{"models":[{"name":"qwen3:8b","size":1},{"name":"llava:7b","size":2}]}"#.utf8)
        #expect(LiveStatusCheckProbe.parseModelNames(tags) == ["qwen3:8b", "llava:7b"])
        #expect(LiveStatusCheckProbe.parseModelNames(Data(#"{"models":[]}"#.utf8)) == [])
        #expect(LiveStatusCheckProbe.parseModelNames(Data("nope".utf8)) == nil)
    }

    @Test func liveProbeWithAnUnusedPortAndNoSearchSocketReportsNothingUp() async {
        let probe = LiveStatusCheckProbe(
            ollamaBaseURL: URL(string: "http://127.0.0.1:9")!,
            searchSocketPath: "/tmp/sakura-status-test-\(UUID().uuidString).sock",
            timeout: 1
        )
        #expect(await probe.installedLocalModels() == nil)
        #expect(await probe.loadedLocalModels() == nil)
        #expect(await probe.searchEngineResponds() == false)
    }
}

private actor StepCollector {
    private(set) var steps: [StatusCheckStep] = []
    func add(_ step: StatusCheckStep) { steps.append(step) }
}
