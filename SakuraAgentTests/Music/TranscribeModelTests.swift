import Testing
import Foundation
import AVFoundation
@testable import SakuraAgent

/// Plays generated sound in blocks, as the microphone would, and stays open until stopped.
private final class FakeSampleSource: AudioSampleSource, @unchecked Sendable {
    let samples: [Float]
    private var continuation: AsyncStream<[Float]>.Continuation?
    init(samples: [Float]) { self.samples = samples }

    func start() async throws -> (sampleRate: Double, samples: AsyncStream<[Float]>) {
        let (stream, continuation) = AsyncStream<[Float]>.makeStream()
        self.continuation = continuation
        for start in stride(from: 0, to: samples.count, by: 4096) {
            continuation.yield(Array(samples[start..<min(start + 4096, samples.count)]))
        }
        return (SyntheticAudio.sampleRate, stream)
    }

    func stop() { continuation?.finish() }
}

@MainActor
struct TranscribeModelTests {
    private func settings(allowed: Bool) -> MusicSettings {
        let suite = UserDefaults(suiteName: "TranscribeModelTests-\(UUID().uuidString)")!
        let settings = MusicSettings(defaults: suite)
        settings.allowsAutomaticTranscription = allowed
        return settings
    }

    private func tune() -> [Float] {
        var samples = SyntheticAudio.silence(seconds: 0.2)
        for midi in [60.0, 64, 67, 72, 67, 64, 60, 64] {
            samples += SyntheticAudio.tone(midis: [midi], seconds: 0.5, amplitude: 0.4, harmonics: 4)
            samples += SyntheticAudio.silence(seconds: 0.1)
        }
        return samples + SyntheticAudio.silence(seconds: 0.3)
    }

    private func waitForStage(_ model: TranscribeModel, _ done: (TranscribeStage) -> Bool) async {
        for _ in 0..<400 where !done(model.stage) { try? await Task.sleep(for: .milliseconds(50)) }
    }

    @Test func transcriptionIsOffUntilTheSettingIsOn() {
        #expect(!MusicSettings(defaults: UserDefaults(suiteName: "TranscribeModelTests-\(UUID().uuidString)")!).allowsAutomaticTranscription)
        let model = TranscribeModel(settings: settings(allowed: false), source: FakeSampleSource(samples: tune()))
        #expect(!model.isAllowed)
        model.startRecording()
        #expect(model.stage == .idle)
        model.transcribe(file: URL(fileURLWithPath: "/tmp/none.wav"))
        #expect(model.stage == .idle)
    }

    @Test func recordingThenStoppingGivesAScoreToCheck() async {
        let model = TranscribeModel(settings: settings(allowed: true), source: FakeSampleSource(samples: tune()))
        model.choice = .piano
        model.startRecording()
        #expect(model.stage == .recording)
        await waitForStage(model) { _ in model.recordedSeconds >= 5 }
        model.stopRecording()
        await waitForStage(model) { $0 == .review }
        #expect(model.stage == .review)
        #expect(model.result?.instrument == .piano)
        #expect((model.result?.noteCount ?? 0) >= 6)
    }

    @Test func aFileIsTranscribedToo() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tune-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let samples = tune()
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: SyntheticAudio.sampleRate, channels: 1, interleaved: false))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)))
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for (index, sample) in samples.enumerated() { buffer.floatChannelData?[0][index] = sample }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)

        let model = TranscribeModel(settings: settings(allowed: true), source: FakeSampleSource(samples: []))
        model.choice = .piano
        model.transcribe(file: url)
        await waitForStage(model) { $0 == .review }
        #expect(model.stage == .review)
        #expect(model.result?.score.measureCount ?? 0 >= 1)
    }

    @Test func aTooShortRecordingExplainsItself() async {
        let model = TranscribeModel(settings: settings(allowed: true), source: FakeSampleSource(samples: SyntheticAudio.silence(seconds: 0.3)))
        model.startRecording()
        await waitForStage(model) { _ in model.recordedSeconds > 0.2 }
        model.stopRecording()
        await waitForStage(model) { if case .failed = $0 { return true } else { return false } }
        if case .failed = model.stage {} else { Issue.record("expected a failure message") }
    }

    @Test func closingStopsTheRecording() async {
        let model = TranscribeModel(settings: settings(allowed: true), source: FakeSampleSource(samples: tune()))
        model.startRecording()
        model.stopEverything()
        #expect(model.stage == .idle)
    }

    @Test func aCheckedScoreCanBeSaved() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("transcribe-save-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = TranscribeModel(settings: settings(allowed: true), source: FakeSampleSource(samples: []), store: WrittenScoreStore(directory: folder))
        let content = MIDIFileContent(
            ticksPerQuarterNote: 480, notes: [MIDINoteSpan(startTick: 0, endTick: 480, midiNumber: 60)],
            tempoBeatsPerMinute: 100, beatsPerMeasure: 4, beatUnit: 4, keyFifths: 0, title: "x"
        )
        let score = try MIDIScoreBuilder.buildScore(from: content, fallbackTitle: "x")
        let url = model.save(score, named: "My recording")
        #expect(url != nil)
        #expect(model.savedURL == url)
    }
}
