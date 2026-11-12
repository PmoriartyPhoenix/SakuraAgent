import Testing
@testable import SakuraAgent

struct RouterModelResolverTests {
    private let catalog = ModelCapabilityCatalog(entries: [
        ModelCapabilityEntry(modelName: "qwen3:8b", strengths: [.general], isRouterCandidate: true),
        ModelCapabilityEntry(modelName: "qwen3:4b", strengths: [.general, .smallFast], isRouterCandidate: true),
        ModelCapabilityEntry(modelName: "deepseek-r1:8b", strengths: [.reasoning], isRouterCandidate: false),
        ModelCapabilityEntry(modelName: "qwen2.5-coder:7b", strengths: [.code], isRouterCandidate: false),
        ModelCapabilityEntry(modelName: "qwen3.6:27b", strengths: [.general, .reasoning], isRouterCandidate: false),
        ModelCapabilityEntry(modelName: "llama3.2:1b", strengths: [.general], isRouterCandidate: false),
    ])
    private let resolver = RouterModelResolver()

    private func model(_ name: String, _ gigabytes: Double) -> InstalledModel {
        InstalledModel(name: name, sizeBytes: Int64(gigabytes * 1_000_000_000))
    }

    @Test func prefersTheLargestQwenGeneralModelInTheSizeBand() {
        let pick = resolver.resolve(installedModels: [model("qwen3:4b", 2.5), model("qwen3:8b", 5.2), model("deepseek-r1:8b", 5.2)], catalog: catalog)
        #expect(pick == "qwen3:8b")
    }

    @Test func fallsBackToDeepseekWhenNoQwenQualifies() {
        #expect(resolver.resolve(installedModels: [model("deepseek-r1:8b", 5.2)], catalog: catalog) == "deepseek-r1:8b")
    }

    @Test func modelsOutsideTheSizeBandAreIgnored() {
        #expect(resolver.resolve(installedModels: [model("llama3.2:1b", 1.3), model("qwen3.6:27b", 17)], catalog: catalog) == nil)
    }

    @Test func codeOnlyModelsNeverRoute() {
        #expect(resolver.resolve(installedModels: [model("qwen2.5-coder:7b", 4.7)], catalog: catalog) == nil)
    }

    @Test func nothingInstalledMeansNoPick() {
        #expect(resolver.resolve(installedModels: [], catalog: catalog) == nil)
    }
}
