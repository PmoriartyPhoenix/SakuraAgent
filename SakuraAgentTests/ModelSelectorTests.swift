import Testing
import Foundation
@testable import SakuraAgent

struct ModelSelectorTests {
    private let catalog = ModelCapabilityCatalog(entries: [
        ModelCapabilityEntry(modelName: "qwen3:8b", strengths: [.general, .japanese], isRouterCandidate: true),
        ModelCapabilityEntry(modelName: "qwen2.5-coder:7b", strengths: [.code], isRouterCandidate: false),
    ])

    private func makeOverrideStore() -> ManualModelOverrideStore {
        let suiteName = "SakuraAgentTests.ModelSelectorTests.\(UUID().uuidString)"
        return ManualModelOverrideStore(defaults: UserDefaults(suiteName: suiteName)!)
    }

    @Test func pinnedModelWinsEvenForALongQuestion() async {
        let overrideStore = makeOverrideStore()
        overrideStore.setPinnedModel("qwen2.5-coder:7b")
        // Router would pick qwen3:8b if it ran — the pin should win instead.
        let client = FakeRouterInferenceClient(behavior: .reply(#"{"model":"qwen3:8b","reason":"router choice","needs_web":false}"#))
        let selector = ModelSelector(router: LocalModelRouter(client: client, catalog: catalog), overrideStore: overrideStore)

        let decision = await selector.selectModel(
            for: "This is a nice and long question that would normally go to the router",
            mode: "general",
            language: "en",
            installedModelNames: ["qwen3:8b", "qwen2.5-coder:7b"],
            fallbackModelName: "qwen3:8b"
        )

        #expect(decision.modelName == "qwen2.5-coder:7b")
    }

    @Test func shortInputSkipsTheRouterWhenNotPinned() async {
        let overrideStore = makeOverrideStore()
        let client = FakeRouterInferenceClient(behavior: .reply(#"{"model":"qwen2.5-coder:7b","reason":"should not be used","needs_web":false}"#))
        let selector = ModelSelector(router: LocalModelRouter(client: client, catalog: catalog), overrideStore: overrideStore)

        let decision = await selector.selectModel(
            for: "ok",
            mode: "general",
            language: "en",
            installedModelNames: ["qwen3:8b", "qwen2.5-coder:7b"],
            fallbackModelName: "qwen3:8b"
        )

        #expect(decision.modelName == "qwen3:8b")
    }

    @Test func longUnpinnedInputGoesToTheRouter() async {
        let overrideStore = makeOverrideStore()
        let client = FakeRouterInferenceClient(behavior: .reply(#"{"model":"qwen2.5-coder:7b","reason":"code question","needs_web":false}"#))
        let selector = ModelSelector(router: LocalModelRouter(client: client, catalog: catalog), overrideStore: overrideStore)

        let decision = await selector.selectModel(
            for: "Please write a merge sort implementation in Swift",
            mode: "general",
            language: "en",
            installedModelNames: ["qwen3:8b", "qwen2.5-coder:7b"],
            fallbackModelName: "qwen3:8b"
        )

        #expect(decision.modelName == "qwen2.5-coder:7b")
    }
}
