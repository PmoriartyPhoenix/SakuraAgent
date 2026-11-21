import Testing
import Foundation
@testable import SakuraAgent

private struct FakeMapSearcher: MapSearching {
    let places: [MapPlace]
    func search(query: String) async -> [MapPlace] { places }
}

private struct FakeInstalledModelLister: InstalledModelListing {
    func installedModels() async -> [InstalledModel] { [InstalledModel(name: "a", sizeBytes: 1_000_000_000)] }
}

private struct FakePanelMemberClient: PanelMemberClient {
    func answer(question: String, modelName: String, language: SupportedLanguage) async -> String? { "model answer" }
}

struct DeterministicLookupAgentTests {
    private let jiyuu = DictionaryEntry(kanji: "自由", reading: "じゆう", glosses: ["freedom", "liberty"], source: .jmdict)

    private func agent() -> DeterministicLookupAgent {
        DeterministicLookupAgent { text in text == "自由" || text == "freedom" ? [jiyuu] : [] }
    }

    @Test func japaneseWordIsLookedUp() {
        let note = agent().note(for: "自由の意味")
        #expect(note?.kind == .dictionary)
        #expect(note?.text.contains("freedom") == true)
        #expect(note?.detail != nil)
    }

    @Test func englishPhraseForJapaneseIsLookedUp() {
        #expect(agent().note(for: "how do you say freedom in japanese")?.text.contains("自由") == true)
    }

    @Test func plainEnglishQuestionIsNotADictionaryLookup() {
        #expect(agent().note(for: "what does sakura look like") == nil)
        #expect(agent().note(for: "freedom") == nil)
    }

    @Test func unknownWordReturnsNil() {
        #expect(agent().note(for: "猫猫猫猫") == nil)
    }

    @Test func locationQuestionsAreDetected() {
        #expect(MapsIntentDetector.isLocationQuestion("coffee shops near me"))
        #expect(!MapsIntentDetector.isLocationQuestion("what is photosynthesis"))
    }

    @MainActor
    @Test func dictionaryHitSkipsEveryOtherAgent() async {
        let router = LocalModelRouter(client: FakeRouterInferenceClient(behavior: .reply(#"{"model":"a","reason":"r","needs_web":false}"#)), catalog: ModelCapabilityCatalog(entries: []))
        let panel = EnsemblePanel(router: router, modelLister: FakeInstalledModelLister(), memberClient: FakePanelMemberClient(), dictionaryAgent: agent(), mapSearcher: FakeMapSearcher(places: []))
        let result = await panel.run(question: "自由", mode: .generalHelper, language: .japanese, answeringModelName: "main", webSearch: { _ in "web" }, reporter: EnsembleStatusReporter())
        #expect(result.notes.map(\.kind) == [.dictionary])
    }

    @MainActor
    @Test func locationQuestionAddsAMapsAgent() async {
        let router = LocalModelRouter(client: FakeRouterInferenceClient(behavior: .reply(#"{"model":"a","reason":"r","needs_web":false}"#)), catalog: ModelCapabilityCatalog(entries: []))
        let panel = EnsemblePanel(
            router: router, modelLister: FakeInstalledModelLister(), memberClient: FakePanelMemberClient(),
            mathExtractor: MathExpressionExtractor(client: FakeMathExpressionExtractionInferenceClient(behavior: .fail)),
            dictionaryAgent: agent(), mapSearcher: FakeMapSearcher(places: [MapPlace(name: "Blue Bottle", address: "1 Main St", latitude: 37.77, longitude: -122.42)])
        )
        let result = await panel.run(question: "coffee shops near me", mode: .generalHelper, language: .english, answeringModelName: "main", webSearch: nil, reporter: EnsembleStatusReporter())
        #expect(result.notes.contains { $0.kind == .maps })
        #expect(result.mapPlaces.map(\.name) == ["Blue Bottle"])
        #expect(result.notes.contains { $0.kind == .model })
    }
}
