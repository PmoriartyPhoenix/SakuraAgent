import Foundation
import Observation

/// The parts of the Music window, in the order they are offered.
enum MusicTab: String, CaseIterable, Identifiable {
    case playAlong
    case learnToWrite
    case compose
    case transcribe
    case tune
    case find
    case scan

    var id: String { rawValue }

    var title: String {
        switch self {
        case .playAlong: return appString("Play Along")
        case .learnToWrite: return appString("Learn to Write")
        case .compose: return appString("Compose")
        case .transcribe: return appString("Transcribe")
        case .tune: return appString("Tune")
        case .find: return appString("Find")
        case .scan: return appString("Scan")
        }
    }

    /// Parts that make sound or listen, so leaving them must stop the microphone.
    var usesMicrophone: Bool { self == .playAlong || self == .learnToWrite || self == .transcribe || self == .tune }
}

/// What the Music window is showing: the piece, the part, and the one-time suggestion to tune first.
@MainActor
@Observable
final class MusicWindowModel {
    var tab = MusicTab.playAlong
    private(set) var score: MusicScore?
    /// Changes with each new piece, so Play Along starts fresh for it.
    private(set) var scoreVersion = 0
    private(set) var tunePromptDismissed = false
    private(set) var message: String?
    /// A downloaded PDF or picture waiting to be scanned.
    private(set) var fileToScan: URL?

    private let settings: MusicSettings
    private let importer: ScoreImporter

    init(settings: MusicSettings = MusicSettings(), importer: ScoreImporter = ScoreImporter()) {
        self.settings = settings
        self.importer = importer
    }

    /// The parts to offer now; Transcribe only when the setting allows it.
    var availableTabs: [MusicTab] {
        MusicTab.allCases.filter { $0 != .transcribe || settings.allowsAutomaticTranscription }
    }

    /// Whether to suggest tuning: the setting is on, it has not been dismissed or used, and the part is a playing one.
    var shouldSuggestTuning: Bool {
        settings.promptsToTuneFirst && !tunePromptDismissed && (tab == .playAlong || tab == .learnToWrite)
    }

    func dismissTunePrompt() { tunePromptDismissed = true }

    func goToTuner() {
        tunePromptDismissed = true
        tab = .tune
    }

    func use(_ newScore: MusicScore, then next: MusicTab = .playAlong) {
        score = newScore
        scoreVersion += 1
        fileToScan = nil
        message = nil
        tab = next
    }

    func scan(_ file: URL) {
        fileToScan = file
        tab = .scan
    }

    func open(file url: URL) async {
        do {
            use(try await importer.importScore(from: url))
        } catch {
            message = appString("This file could not be opened. Choose a MusicXML (.musicxml, .mxl) or MIDI (.mid) file.")
        }
    }

    func openSample(_ sample: BundledSampleScore) async {
        do {
            use(try await BundledSampleScores.load(sample))
        } catch {
            message = appString("This sample could not be opened.")
        }
    }

    func handle(_ outcome: FoundSheetMusicOutcome) {
        switch outcome {
        case .score(let found): use(found)
        case .needsScanning(let file): scan(file)
        }
    }
}
