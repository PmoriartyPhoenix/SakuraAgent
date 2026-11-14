import Foundation
import Observation

/// Drives the Scan Homework window: holds the captured page, runs OCR plus
/// the vision-model reading, keeps the editable candidate list, and hands
/// the accepted equations to the chat. Mirrors `EquationInputCoordinator`'s
/// shape — the chat window wires `onInsertText`.
@MainActor
@Observable
final class HomeworkScanCoordinator {
    enum Phase: Equatable {
        case idle
        case reading
        case ready
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var pageImageData: Data?
    var candidates: [ScannedEquationCandidate] = []
    /// A one-line note shown under the list (for example "No vision model
    /// is installed — showing OCR only").
    private(set) var notice: String?
    /// The text most recently inserted, so the chat's notation-conversion
    /// banner can skip it (same idea as `EquationInputCoordinator.lastInsertedText`).
    private(set) var lastInsertedText = ""
    var onInsertText: ((String) -> Void)?
    /// The reply language, kept current by the chat window (the scan window
    /// is a separate scene and can't read the language controller itself).
    var language: SupportedLanguage = .english

    private let recognizer: any PageTextRecognizing
    private let equationReader: any ImageEquationReading
    private let modelLister: any InstalledModelListing
    private let catalog: ModelCapabilityCatalog

    init(
        recognizer: any PageTextRecognizing = VisionPageTextRecognizer(),
        equationReader: any ImageEquationReading = OllamaHomeworkPageEquationReader(),
        modelLister: any InstalledModelListing = OllamaInstalledModelLister(),
        catalog: ModelCapabilityCatalog = (try? ModelCapabilityCatalogLoader.load()) ?? ModelCapabilityCatalog(entries: [])
    ) {
        self.recognizer = recognizer
        self.equationReader = equationReader
        self.modelLister = modelLister
        self.catalog = catalog
    }

    /// Accepts a new page image (PNG/JPEG bytes) and clears the previous scan.
    func loadPage(imageData: Data) {
        pageImageData = imageData
        candidates = []
        notice = nil
        phase = .idle
    }

    func reset() {
        pageImageData = nil
        candidates = []
        notice = nil
        phase = .idle
    }

    /// OCR first (fast, always available), then the vision model when one is
    /// installed; the merger flags anything the two disagree about.
    func scan() async {
        guard let imageData = pageImageData else { return }
        phase = .reading
        notice = nil

        let lines = await recognizer.recognizeLines(in: imageData)
        let installed = await modelLister.installedModels()
        var readEquations: [ReadEquation]?
        if let visionModelName = EnsemblePanel.visionModelName(installedModels: installed, catalog: catalog) {
            readEquations = await equationReader.readEquations(
                imageData: imageData,
                ocrText: lines.map(\.text).joined(separator: "\n"),
                modelName: visionModelName,
                language: language
            )
            if readEquations == nil {
                notice = String(localized: "The vision model couldn't read the page — showing OCR text only. Check every line.")
            }
        } else {
            notice = String(localized: "No vision model is installed — showing OCR text only. Check every line.")
        }

        candidates = HomeworkScanCandidateMerger.merge(modelEquations: readEquations, ocrLines: lines)
        phase = candidates.isEmpty ? .failed(String(localized: "No equations were found on this page.")) : .ready
    }

    /// Sends the included, non-empty equations to the chat as numbered lines.
    func insertAcceptedEquations() {
        let text = HomeworkScanInsertFormatter.format(candidates)
        guard !text.isEmpty else { return }
        lastInsertedText = text
        onInsertText?(text)
    }
}
