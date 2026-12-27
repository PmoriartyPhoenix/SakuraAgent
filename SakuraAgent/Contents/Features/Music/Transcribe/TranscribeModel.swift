import Foundation
import Observation

enum TranscribeStage: Equatable {
    case idle
    case recording
    case transcribing(progress: Double)
    /// Notes were found; the person checks and corrects them.
    case review
    case failed(String)
}

/// Turns a recording or an audio file into a score for checking. Transcription is a best guess: this model
/// never saves or plays anything by itself, and does nothing at all unless the setting allows it.
@MainActor
@Observable
final class TranscribeModel {
    private(set) var stage = TranscribeStage.idle
    private(set) var result: TranscriptionResult?
    private(set) var savedURL: URL?
    var choice = InstrumentChoice.auto
    /// Seconds recorded so far, while recording.
    private(set) var recordedSeconds = 0.0

    private let settings: MusicSettings
    private let source: AudioSampleSource
    private let store: WrittenScoreStore
    private var recordingTask: Task<Void, Never>?
    private var transcribingTask: Task<Void, Never>?
    private var recorded: [Float] = []
    private var recordedSampleRate = 0.0

    init(settings: MusicSettings = MusicSettings(), source: AudioSampleSource = MicrophoneCapture(), store: WrittenScoreStore = WrittenScoreStore()) {
        self.settings = settings
        self.source = source
        self.store = store
    }

    /// Whether the setting currently allows transcribing; checked each time so a change takes effect at once.
    var isAllowed: Bool { settings.allowsAutomaticTranscription }

    /// Transcribes an audio file.
    func transcribe(file url: URL) {
        guard isAllowed, !isBusy else { return }
        stage = .transcribing(progress: 0)
        let name = url.deletingPathExtension().lastPathComponent
        let pipelineChoice = choice
        transcribingTask = Task { [weak self] in
            do {
                let audio = try await Task.detached { try AudioFileSamples.read(from: url) }.value
                await self?.run(samples: audio.samples, sampleRate: audio.sampleRate, title: name, choice: pipelineChoice)
            } catch AudioFileReadError.tooLong {
                self?.stage = .failed(appString("This recording is longer than 15 minutes. Try a shorter one."))
            } catch {
                self?.stage = .failed(appString("This audio file could not be read."))
            }
        }
    }

    /// Starts recording from the microphone.
    func startRecording() {
        guard isAllowed, !isBusy else { return }
        recorded = []
        recordedSeconds = 0
        stage = .recording
        recordingTask = Task { [weak self] in
            guard let self else { return }
            do {
                let started = try await source.start()
                recordedSampleRate = started.sampleRate
                for await block in started.samples {
                    recorded += block
                    recordedSeconds = Double(recorded.count) / started.sampleRate
                    if recordedSeconds >= AudioFileSamples.maximumSeconds { break }
                }
            } catch MicrophoneCaptureError.permissionDenied {
                stage = .failed(appString("SakuraAgent does not have permission to use the microphone. You can allow it in System Settings."))
            } catch {
                stage = .failed(appString("The microphone could not be started."))
            }
        }
    }

    /// Stops recording and transcribes what was heard.
    func stopRecording() {
        guard stage == .recording else { return }
        source.stop()
        recordingTask?.cancel()
        recordingTask = nil
        let samples = recorded
        let rate = recordedSampleRate
        recorded = []
        stage = .transcribing(progress: 0)
        let pipelineChoice = choice
        transcribingTask = Task { [weak self] in
            await self?.run(samples: samples, sampleRate: rate, title: appString("Recording"), choice: pipelineChoice)
        }
    }

    /// Closing the window must never leave the microphone on.
    func stopEverything() {
        source.stop()
        recordingTask?.cancel()
        transcribingTask?.cancel()
        recorded = []
        if isBusy { stage = .idle }
    }

    private var isBusy: Bool {
        switch stage {
        case .recording, .transcribing: return true
        default: return false
        }
    }

    private func run(samples: [Float], sampleRate: Double, title: String, choice: InstrumentChoice) async {
        var pipeline = TranscriptionPipeline()
        pipeline.choice = choice
        let model = self
        let outcome = await Task.detached { () -> Result<TranscriptionResult, Error> in
            Result {
                try pipeline.transcribe(samples: samples, sampleRate: sampleRate, title: title) { fraction in
                    Task { @MainActor in
                        if case .transcribing = model.stage { model.stage = .transcribing(progress: fraction) }
                    }
                }
            }
        }.value
        guard !Task.isCancelled else { return }
        switch outcome {
        case .success(let transcription):
            result = transcription
            stage = .review
        case .failure(TranscriptionError.tooShort):
            stage = .failed(appString("That was too short. Record or choose at least a few seconds of music."))
        case .failure(TranscriptionError.noSound):
            stage = .failed(appString("No music could be heard. Check the volume or the microphone and try again."))
        case .failure(TranscriptionError.noNotes):
            stage = .failed(appString("No notes could be made out in this recording."))
        case .failure:
            stage = .failed(appString("This recording could not be turned into notes."))
        }
    }

    /// Keeps the checked score (after corrections) as a normal piece.
    @discardableResult
    func save(_ corrected: MusicScore, named name: String) -> URL? {
        guard let url = try? store.save(corrected, named: name) else { return nil }
        savedURL = url
        return url
    }

    func reset() {
        stopEverything()
        stage = .idle
        result = nil
        savedURL = nil
    }
}
