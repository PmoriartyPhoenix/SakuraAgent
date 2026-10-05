import Testing
import Foundation
@testable import SakuraAgent

struct ModelCapabilityCatalogTests {
    private let catalog = ModelCapabilityCatalog(entries: [
        ModelCapabilityEntry(modelName: "qwen3:8b", strengths: [.general, .japanese], isRouterCandidate: true),
        ModelCapabilityEntry(modelName: "deepseek-r1:8b", strengths: [.reasoning], isRouterCandidate: false),
        ModelCapabilityEntry(modelName: "qwen2.5-coder:7b", strengths: [.code], isRouterCandidate: false),
    ])

    @Test func strengthsLooksUpByModelName() {
        #expect(catalog.strengths(for: "deepseek-r1:8b") == [.reasoning])
        #expect(catalog.strengths(for: "not-a-real-model") == [])
    }

    @Test func modelNamesWithStrengthFiltersCorrectly() {
        #expect(catalog.modelNames(with: .code) == ["qwen2.5-coder:7b"])
        #expect(catalog.modelNames(with: .japanese) == ["qwen3:8b"])
    }

    @Test func routerCandidateModelNamesOnlyIncludesCandidates() {
        #expect(catalog.routerCandidateModelNames == ["qwen3:8b"])
    }

    @Test func promptDescriptionMentionsEveryModel() {
        let description = catalog.promptDescription
        #expect(description.contains("qwen3:8b"))
        #expect(description.contains("deepseek-r1:8b"))
        #expect(description.contains("qwen2.5-coder:7b"))
    }

    @Test func decodesFromJSON() throws {
        let json = """
        { "entries": [
            { "modelName": "qwen3:8b", "strengths": ["general", "japanese"], "isRouterCandidate": true }
        ] }
        """
        let decoded = try JSONDecoder().decode(ModelCapabilityCatalog.self, from: Data(json.utf8))
        #expect(decoded.strengths(for: "qwen3:8b") == [.general, .japanese])
    }

    @Test func loaderThrowsWhenResourceMissing() {
        #expect(throws: ModelCapabilityCatalogError.resourceNotFound) {
            try ModelCapabilityCatalogLoader.load(bundle: Bundle(for: BundleMarker.self), resourceName: "DoesNotExist")
        }
    }
}

private final class BundleMarker {}
