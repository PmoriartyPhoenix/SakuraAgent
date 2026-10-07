import Testing
import ManifoldKit
@testable import SakuraAgent

struct OllamaModelResidencyPolicyTests {
    @Test func heavyModelGetsAShortIdleTimeoutThatEvictsOnMemoryWarning() {
        let policy = OllamaModelResidencyPolicy.keepAlivePolicy(forModelName: "qwen3.6:27b")
        #expect(policy.idleTimeout == 60)
        #expect(policy.evictOnMemoryWarning)
    }

    @Test func ordinaryModelsNeverAutoUnload() {
        let policy = OllamaModelResidencyPolicy.keepAlivePolicy(forModelName: "qwen3:8b")
        #expect(policy == .never)
    }

    @Test func unknownModelsDefaultToNeverAutoUnload() {
        let policy = OllamaModelResidencyPolicy.keepAlivePolicy(forModelName: "some-future-model:1b")
        #expect(policy == .never)
    }
}
