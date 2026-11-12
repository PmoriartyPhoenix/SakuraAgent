import Testing
import Foundation
@testable import SakuraAgent

struct UserModelCategoryStoreTests {
    private func makeStore() -> UserModelCategoryStore {
        UserModelCategoryStore(defaults: UserDefaults(suiteName: "UserModelCategoryStoreTests.\(UUID().uuidString)")!)
    }

    @Test func assignmentsPersistAndAccumulate() {
        let store = makeStore()
        store.assign(modelName: "llama3.2-vision:11b", strength: .vision)
        store.assign(modelName: "llama3.2-vision:11b", strength: .general)
        store.assign(modelName: "llama3.2-vision:11b", strength: .vision)
        #expect(store.assignments["llama3.2-vision:11b"] == [.vision, .general])
    }

    @Test func mergingAddsUnknownModelsAndExtendsKnownOnes() {
        let base = ModelCapabilityCatalog(entries: [ModelCapabilityEntry(modelName: "a", strengths: [.general], isRouterCandidate: true)])
        let merged = base.merged(with: ["a": [.code], "b": [.vision]])
        #expect(merged.strengths(for: "a") == [.general, .code])
        #expect(merged.strengths(for: "b") == [.vision])
        #expect(merged.entries.first?.isRouterCandidate == true)
    }

    @Test func userChosenModelNamesAreValidatedByShape() {
        #expect(AllowlistedCommandRunner.isValidUserChosenModelName("llama3.2-vision:11b"))
        #expect(AllowlistedCommandRunner.isValidUserChosenModelName("hf.co/user/model:Q4_K_M"))
        #expect(!AllowlistedCommandRunner.isValidUserChosenModelName("--help"))
        #expect(!AllowlistedCommandRunner.isValidUserChosenModelName("a b"))
        #expect(!AllowlistedCommandRunner.isValidUserChosenModelName("x; rm -rf /"))
        #expect(!AllowlistedCommandRunner.isValidUserChosenModelName(""))
    }

    @Test func runnerRejectsAnInvalidHandTypedName() {
        let runner = AllowlistedCommandRunner(processRunner: FakeProcessRunner(), manifest: RequiredModelManifest(models: []), locateExecutable: { _ in URL(fileURLWithPath: "/x/ollama") })
        #expect(throws: AllowlistedCommandError.invalidModelName("--bad")) {
            _ = try runner.run(.pullUserChosenModel(name: "--bad"))
        }
    }
}
