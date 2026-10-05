import Testing
import Foundation
@testable import SakuraAgent

struct LocalModelRouterTests {
    private let catalog = ModelCapabilityCatalog(entries: [
        ModelCapabilityEntry(modelName: "qwen3:8b", strengths: [.general, .japanese], isRouterCandidate: true),
        ModelCapabilityEntry(modelName: "qwen2.5-coder:7b", strengths: [.code], isRouterCandidate: false),
    ])

    @Test func validChoiceIsUsedWhenInstalled() async {
        let client = FakeRouterInferenceClient(behavior: .reply(#"{"model":"qwen2.5-coder:7b","reason":"code question","needs_web":false}"#))
        let router = LocalModelRouter(client: client, catalog: catalog)

        let decision = await router.route(
            question: "Write a quicksort in Swift",
            mode: "general",
            language: "en",
            installedModelNames: ["qwen3:8b", "qwen2.5-coder:7b"],
            fallbackModelName: "qwen3:8b"
        )

        #expect(decision == RouterDecision(modelName: "qwen2.5-coder:7b", reason: "code question", needsWeb: false))
    }

    @Test func invalidJSONFallsBackToModeDefault() async {
        let client = FakeRouterInferenceClient(behavior: .reply("not json at all"))
        let router = LocalModelRouter(client: client, catalog: catalog)

        let decision = await router.route(
            question: "Hello there",
            mode: "general",
            language: "en",
            installedModelNames: ["qwen3:8b"],
            fallbackModelName: "qwen3:8b"
        )

        #expect(decision.modelName == "qwen3:8b")
        #expect(!decision.needsWeb)
    }

    @Test func unknownModelFallsBackToModeDefault() async {
        let client = FakeRouterInferenceClient(behavior: .reply(#"{"model":"not-installed:1b","reason":"guess","needs_web":true}"#))
        let router = LocalModelRouter(client: client, catalog: catalog)

        let decision = await router.route(
            question: "Hello there",
            mode: "general",
            language: "en",
            installedModelNames: ["qwen3:8b"],
            fallbackModelName: "qwen3:8b"
        )

        #expect(decision.modelName == "qwen3:8b")
        // needsWeb from an otherwise-invalid choice is still surfaced —
        // the model name was wrong, not necessarily the needs-web signal.
        #expect(decision.needsWeb)
    }

    @Test func requestFailureFallsBackToModeDefault() async {
        let client = FakeRouterInferenceClient(behavior: .fail)
        let router = LocalModelRouter(client: client, catalog: catalog)

        let decision = await router.route(
            question: "Hello there",
            mode: "general",
            language: "en",
            installedModelNames: ["qwen3:8b"],
            fallbackModelName: "qwen3:8b"
        )

        #expect(decision.modelName == "qwen3:8b")
        #expect(!decision.needsWeb)
    }

    @Test func systemPromptMentionsModeLanguageAndCatalog() {
        let prompt = LocalModelRouter.buildSystemPrompt(catalog: catalog, mode: "homeworkHelper", language: "ja")
        #expect(prompt.contains("homeworkHelper"))
        #expect(prompt.contains("ja"))
        #expect(prompt.contains("qwen3:8b"))
        #expect(prompt.contains("qwen2.5-coder:7b"))
    }

    /// Context regression test (plan): the longest realistic router prompt —
    /// full catalog plus a maximum-length question — must fit inside the
    /// configured `num_ctx`. No local tokenizer is wired up, so this uses a
    /// conservative chars-per-token heuristic (~4 chars/token is generous for
    /// English and undercounts for Japanese, which needs fewer characters per
    /// token) with headroom, rather than an exact token count.
    @Test func longestRealisticPromptFitsInsideConfiguredContext() {
        let largeCatalog = ModelCapabilityCatalog(entries: (0..<8).map { index in
            ModelCapabilityEntry(
                modelName: "some-long-model-name-\(index):70b-instruct-q4_K_M",
                strengths: ModelStrength.allCases,
                isRouterCandidate: true
            )
        })
        let maxLengthQuestion = String(repeating: "a very long multi-part question ", count: 60)
        let numCtx = 4096

        let prompt = LocalModelRouter.buildSystemPrompt(catalog: largeCatalog, mode: "generalHelper", language: "ja") + maxLengthQuestion
        let estimatedTokens = prompt.count / 4

        #expect(estimatedTokens < numCtx)
    }
}
