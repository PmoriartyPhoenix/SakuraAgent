import Testing
@testable import SakuraAgent

struct ModelCoverageTests {
    private let catalog = ModelCapabilityCatalog(entries: [
        ModelCapabilityEntry(modelName: "gen", strengths: [.general], isRouterCandidate: true),
        ModelCapabilityEntry(modelName: "think", strengths: [.reasoning], isRouterCandidate: false),
        ModelCapabilityEntry(modelName: "coder", strengths: [.code], isRouterCandidate: false),
        ModelCapabilityEntry(modelName: "eyes", strengths: [.vision], isRouterCandidate: false),
    ])
    private let manifest = RequiredModelManifest(models: [
        ManifestModelEntry(name: "gen", required: true),
        ManifestModelEntry(name: "coder", required: false),
        ManifestModelEntry(name: "eyes", required: false),
    ])

    @Test func allFourCategoriesCoveredMeansNothingMissing() {
        #expect(ModelCoverage.missingCategories(installedModelNames: ["gen", "think", "coder", "eyes"], catalog: catalog).isEmpty)
    }

    @Test func missingCategoriesAreReportedInOrder() {
        #expect(ModelCoverage.missingCategories(installedModelNames: ["gen"], catalog: catalog) == [.code, .vision, .thinking])
    }

    @Test func noModelsInstalledMeansEveryCategoryMissing() {
        #expect(ModelCoverage.missingCategories(installedModelNames: [], catalog: catalog) == ModelCategory.allCases)
    }

    @Test func unknownModelsCoverNothing() {
        #expect(ModelCoverage.missingCategories(installedModelNames: ["mystery"], catalog: catalog).count == 4)
    }

    @Test func recommendationsComeFromTheManifestAndSkipInstalledModels() {
        let recommended = ModelCoverage.recommendedModelNames(
            for: [.code, .vision, .thinking],
            installedModelNames: ["gen", "coder"],
            manifest: manifest,
            catalog: catalog
        )
        #expect(recommended == ["eyes"])
    }

    @Test func connectorsFillCategoriesTheirStrengthsCover() {
        // Anthropic covers general/code/reasoning/vision; Kimi has no vision.
        #expect(ModelCoverage.missingCategories(installedModelNames: [], catalog: catalog, connectorServices: [.anthropic]).isEmpty)
        #expect(ModelCoverage.missingCategories(installedModelNames: [], catalog: catalog, connectorServices: [.kimi]) == [.vision])
        #expect(ModelCoverage.missingCategories(installedModelNames: [], catalog: catalog, connectorServices: [.local]) == ModelCategory.allCases)
    }

    @Test func coveredByConnectorsReportsOnlyCategoriesWithNoLocalModel() {
        let covered = ModelCoverage.categoriesCoveredByConnectors(installedModelNames: ["gen"], catalog: catalog, connectorServices: [.openAI])
        #expect(covered.map(\.category) == [.code, .vision, .thinking])
        #expect(covered.allSatisfy { $0.service == .openAI })
        #expect(ModelCoverage.categoriesCoveredByConnectors(installedModelNames: ["gen", "think", "coder", "eyes"], catalog: catalog, connectorServices: [.openAI]).isEmpty)
    }
}
