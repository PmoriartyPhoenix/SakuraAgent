import Testing
import Foundation
import CoreGraphics
@testable import SakuraAgent

private struct FakePageTextRecognizer: PageTextRecognizing {
    let lines: [RecognizedPageLine]
    func recognizeLines(in imageData: Data) async -> [RecognizedPageLine] { lines }
}

private struct FakeEquationReader: ImageEquationReading {
    let equations: [ReadEquation]?
    func readEquations(imageData: Data, ocrText: String, modelName: String, language: SupportedLanguage) async -> [ReadEquation]? { equations }
}

private struct FakeModelLister: InstalledModelListing {
    let models: [InstalledModel]
    func installedModels() async -> [InstalledModel] { models }
}

@MainActor
struct HomeworkScanCoordinatorTests {
    private let catalog = ModelCapabilityCatalog(entries: [
        ModelCapabilityEntry(modelName: "eyes", strengths: [.vision], isRouterCandidate: false),
    ])
    private let ocrLine = RecognizedPageLine(text: "2x + 3 = 11", normalizedBounds: CGRect(x: 0, y: 0, width: 1, height: 0.1))

    private func makeCoordinator(models: [InstalledModel], equations: [ReadEquation]?, lines: [RecognizedPageLine]) -> HomeworkScanCoordinator {
        HomeworkScanCoordinator(
            recognizer: FakePageTextRecognizer(lines: lines),
            equationReader: FakeEquationReader(equations: equations),
            modelLister: FakeModelLister(models: models),
            catalog: catalog
        )
    }

    @Test func scanWithAVisionModelProducesCandidates() async {
        let coordinator = makeCoordinator(
            models: [InstalledModel(name: "eyes", sizeBytes: 3_000_000_000)],
            equations: [ReadEquation(problemNumber: "1", latex: "2x+3=11", expression: "2*x + 3 = 11")],
            lines: [ocrLine]
        )
        coordinator.loadPage(imageData: Data([1]))
        await coordinator.scan()

        #expect(coordinator.phase == .ready)
        #expect(coordinator.candidates.count == 1)
        #expect(coordinator.notice == nil)
    }

    @Test func scanWithoutAVisionModelFallsBackToOCRAndSaysSo() async {
        let coordinator = makeCoordinator(models: [], equations: nil, lines: [ocrLine])
        coordinator.loadPage(imageData: Data([1]))
        await coordinator.scan()

        #expect(coordinator.phase == .ready)
        #expect(coordinator.notice != nil)
        let allFlagged = coordinator.candidates.allSatisfy { $0.needsReview }
        #expect(allFlagged)
    }

    @Test func aPageWithNoEquationsFails() async {
        let coordinator = makeCoordinator(models: [], equations: nil, lines: [])
        coordinator.loadPage(imageData: Data([1]))
        await coordinator.scan()

        if case .failed = coordinator.phase {} else { Issue.record("expected a failed phase") }
    }

    @Test func insertSendsNumberedTextAndRemembersIt() async {
        let coordinator = makeCoordinator(
            models: [InstalledModel(name: "eyes", sizeBytes: 3_000_000_000)],
            equations: [ReadEquation(problemNumber: nil, latex: "", expression: "x + 1 = 2")],
            lines: [ocrLine]
        )
        var inserted: String?
        coordinator.onInsertText = { inserted = $0 }
        coordinator.loadPage(imageData: Data([1]))
        await coordinator.scan()
        coordinator.insertAcceptedEquations()

        #expect(inserted == "1) x + 1 = 2")
        #expect(coordinator.lastInsertedText == "1) x + 1 = 2")
    }

    @Test func loadingANewPageClearsThePreviousScan() async {
        let coordinator = makeCoordinator(models: [], equations: nil, lines: [ocrLine])
        coordinator.loadPage(imageData: Data([1]))
        await coordinator.scan()
        coordinator.loadPage(imageData: Data([2]))
        #expect(coordinator.candidates.isEmpty)
        #expect(coordinator.phase == .idle)
    }
}

struct OllamaHomeworkPageEquationReaderDecodeTests {
    @Test func decodesProblemsAndDropsEmptyOnes() {
        let json = #"{"problems":[{"number":"1","latex":"x+1=2","expression":"x + 1 = 2"},{"number":"","latex":"","expression":""}]}"#
        let result = OllamaHomeworkPageEquationReader.decode(json)
        #expect(result == [ReadEquation(problemNumber: "1", latex: "x+1=2", expression: "x + 1 = 2")])
    }

    @Test func malformedOrEmptyRepliesDecodeToNil() {
        #expect(OllamaHomeworkPageEquationReader.decode("nope") == nil)
        #expect(OllamaHomeworkPageEquationReader.decode(#"{"problems":[]}"#) == nil)
    }
}
