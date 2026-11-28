import Testing
import Foundation
@testable import SakuraAgent

private struct FakeInstalledModelLister: InstalledModelListing {
    let models: [InstalledModel]
    func installedModels() async -> [InstalledModel] { models }
}

private struct FakePanelMemberClient: PanelMemberClient {
    let repliesByModel: [String: String]
    func answer(question: String, modelName: String, language: SupportedLanguage) async -> String? { repliesByModel[modelName] }
}

private struct FakeImageDescriber: ImageDescribing {
    let description: String?
    func describe(images: [Data], question: String, modelName: String, language: SupportedLanguage) async -> String? { description }
}

private final class QueryRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var queries: [String] = []
    func record(_ query: String) { lock.lock(); queries.append(query); lock.unlock() }
    var recorded: [String] { lock.lock(); defer { lock.unlock() }; return queries }
}

@MainActor
struct EnsemblePanelTests {
    private let visionCatalog = ModelCapabilityCatalog(entries: [
        ModelCapabilityEntry(modelName: "eyes", strengths: [.vision], isRouterCandidate: false),
    ])

    private func makePanel(installed: [InstalledModel], replies: [String: String], routerPick: String, imageDescription: String? = nil) -> EnsemblePanel {
        let router = LocalModelRouter(
            client: FakeRouterInferenceClient(behavior: .reply(#"{"model":"\#(routerPick)","reason":"r","needs_web":false}"#)),
            catalog: ModelCapabilityCatalog(entries: [])
        )
        return EnsemblePanel(
            router: router,
            modelLister: FakeInstalledModelLister(models: installed),
            memberClient: FakePanelMemberClient(repliesByModel: replies),
            mathExtractor: MathExpressionExtractor(client: FakeMathExpressionExtractionInferenceClient(behavior: .fail)),
            imageDescriber: FakeImageDescriber(description: imageDescription),
            catalog: visionCatalog
        )
    }

    private func small(_ name: String) -> InstalledModel { InstalledModel(name: name, sizeBytes: 2_000_000_000) }

    @Test func collectsModelAndWebNotesIntoABrief() async {
        let panel = makePanel(installed: [small("qwen3:4b"), small("main")], replies: ["qwen3:4b": "pink flowers"], routerPick: "qwen3:4b")
        let reporter = EnsembleStatusReporter()

        let result = await panel.run(
            // "right now" is a freshness cue, so the planner includes the web agent;
            // a plain short question is "simple" and gets one model and no web search.
            question: "what does sakura look like right now",
            mode: .generalHelper,
            language: .english,
            answeringModelName: "main",
            webSearch: { _ in "1. Sakura - Wikipedia" },
            reporter: reporter
        )

        #expect(result.notes.map(\.kind) == [.model, .web])
        #expect(result.brief.contains("pink flowers"))
        #expect(result.brief.contains("Sakura - Wikipedia"))
        #expect(reporter.isPanelRunning == false)
        #expect(reporter.panelNotes.count == 2)
    }

    @Test func theAnsweringModelIsNeverAPanelMember() async {
        let panel = makePanel(installed: [small("main")], replies: ["main": "should not appear"], routerPick: "main")
        let result = await panel.run(question: "hi there", mode: .generalHelper, language: .english, answeringModelName: "main", webSearch: nil, reporter: EnsembleStatusReporter())
        #expect(result.notes.isEmpty)
        #expect(result.brief.isEmpty)
    }

    @Test func aMemberThatFailsContributesNothing() async {
        let panel = makePanel(installed: [small("a"), small("b")], replies: ["a": "answer from a"], routerPick: "a")
        let result = await panel.run(question: "question", mode: .generalHelper, language: .english, answeringModelName: nil, webSearch: nil, reporter: EnsembleStatusReporter())
        #expect(result.notes.map(\.title) == ["a"])
    }

    @Test func anAttachedImageIsDescribedAndTheDescriptionDrivesTheWebSearch() async {
        let panel = makePanel(installed: [small("eyes"), small("a")], replies: ["a": "ok"], routerPick: "a", imageDescription: "A pink cherry blossom branch. Photographed outdoors.")
        let recorder = QueryRecorder()

        let result = await panel.run(
            question: "what is this",
            mode: .generalHelper,
            language: .english,
            answeringModelName: nil,
            webSearch: { query in recorder.record(query); return "results" },
            reporter: EnsembleStatusReporter(),
            imageAttachments: [Data([1, 2, 3])]
        )

        #expect(result.notes.first?.kind == .vision)
        #expect(result.notes.first?.title == "eyes")
        #expect(recorder.recorded.first?.contains("A pink cherry blossom branch") == true)
        #expect(!result.notes.contains { $0.kind == .model && $0.title == "eyes" })
    }

    @Test func anImageWithNoVisionModelInstalledSaysSoInsteadOfDroppingIt() async {
        let panel = makePanel(installed: [small("a")], replies: ["a": "ok"], routerPick: "a")
        let result = await panel.run(question: "what is this", mode: .generalHelper, language: .english, answeringModelName: nil, webSearch: nil, reporter: EnsembleStatusReporter(), imageAttachments: [Data([1])])

        #expect(result.notes.first?.kind == .vision)
        #expect(result.notes.first?.text.contains("no vision model") == true)
    }

    @Test func theMemberLimitOverrideCapsThePanel() async {
        let catalog = ModelCapabilityCatalog(entries: [
            ModelCapabilityEntry(modelName: "a", strengths: [.general], isRouterCandidate: true),
            ModelCapabilityEntry(modelName: "b", strengths: [.code], isRouterCandidate: false),
        ])
        let router = LocalModelRouter(client: FakeRouterInferenceClient(behavior: .reply(#"{"model":"a","reason":"r","needs_web":false}"#)), catalog: catalog)
        let panel = EnsemblePanel(
            router: router,
            modelLister: FakeInstalledModelLister(models: [small("a"), small("b")]),
            memberClient: FakePanelMemberClient(repliesByModel: ["a": "A", "b": "B"]),
            mathExtractor: MathExpressionExtractor(client: FakeMathExpressionExtractionInferenceClient(behavior: .fail)),
            catalog: catalog
        )
        let result = await panel.run(question: "q", mode: .generalHelper, language: .english, answeringModelName: nil, webSearch: nil, reporter: EnsembleStatusReporter(), maximumModelMembers: 1)
        #expect(result.notes.count == 1)
    }

    @Test func theSmallestVisionModelIsChosen() {
        let installed = [InstalledModel(name: "big-eyes", sizeBytes: 9_000_000_000), InstalledModel(name: "eyes", sizeBytes: 3_000_000_000)]
        let catalog = ModelCapabilityCatalog(entries: [
            ModelCapabilityEntry(modelName: "big-eyes", strengths: [.vision], isRouterCandidate: false),
            ModelCapabilityEntry(modelName: "eyes", strengths: [.vision], isRouterCandidate: false),
        ])
        #expect(EnsemblePanel.visionModelName(installedModels: installed, catalog: catalog) == "eyes")
    }
}
