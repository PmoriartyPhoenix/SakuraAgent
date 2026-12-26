import Foundation

enum MusicListeningStatus: Equatable {
    case stopped
    case listening
    case failed(MicrophoneCaptureError)
}

/// Listens to a sound source and keeps the live Pitch Meter, the Tuner reading and the Auto instrument
/// guess up to date. It owns no sound hardware itself: the source is passed in, so tests use generated sound
/// and the app uses the microphone. When Auto picks a different instrument, the analysis restarts with
/// that instrument's range so the notes come out right.
@MainActor
@Observable
final class MusicListeningSession {
    private(set) var status = MusicListeningStatus.stopped
    private(set) var meterDisplay = PitchMeterDisplay.idle
    private(set) var tunerReading: TunerReading?
    private(set) var detection: InstrumentDetection?
    private(set) var activeProfile = InstrumentProfile.generic

    var choice = InstrumentChoice.auto {
        didSet { if choice != oldValue { profileChanged() } }
    }
    var referenceA4Hz = PitchMath.defaultReferenceA4Hz {
        didSet { applySettings() }
    }
    var calibrationCents = 0.0 {
        didSet { applySettings() }
    }
    var tuningTargetMidi: Int? {
        didSet { applySettings() }
    }
    /// The sounding note the score asks for; nil with no score open.
    var expectedSoundingMidi: Int? {
        didSet { meter.expectedSoundingMidi = expectedSoundingMidi }
    }

    /// Called for every analysis frame with its time in seconds since listening began (steady even when
    /// the analysis restarts for another instrument). Play Along uses this as its clock.
    var onFrame: ((AnalysisFrame, Double) -> Void)?
    /// Seconds of sound received so far.
    private(set) var audioSeconds = 0.0

    private let source: AudioSampleSource
    private let tuning: AnalysisTuning
    private var analyzer: AudioAnalyzer?
    private var sampleRate = 0.0
    private var meter = PitchMeterModel()
    private var tuner = TunerModel()
    private var detector = InstrumentDetector()
    private var task: Task<Void, Never>?
    /// `audioSeconds` when the current analyzer was created, so frame times stay on one clock.
    private var analyzerStartSeconds = 0.0

    init(source: AudioSampleSource, tuning: AnalysisTuning = .tuner) {
        self.source = source
        self.tuning = tuning
    }

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in await self?.run() }
    }

    func stop() {
        task?.cancel()
        task = nil
        source.stop()
        if status == .listening { status = .stopped }
        meter.reset()
        meterDisplay = .idle
        tunerReading = nil
    }

    /// Waits until the source has run out of sound (used by tests and file analysis).
    func waitUntilFinished() async { await task?.value }

    private func run() async {
        let started: (sampleRate: Double, samples: AsyncStream<[Float]>)
        do {
            started = try await source.start()
        } catch let error as MicrophoneCaptureError {
            status = .failed(error)
            task = nil
            return
        } catch {
            status = .failed(.couldNotStart)
            task = nil
            return
        }
        sampleRate = started.sampleRate
        status = .listening
        applySettings()
        rebuildAnalyzer()
        for await block in started.samples {
            if Task.isCancelled { break }
            process(block)
        }
        if status == .listening { status = .stopped }
        task = nil
    }

    private func process(_ block: [Float]) {
        guard var current = analyzer else { return }
        let frames = current.append(block)
        analyzer = current
        audioSeconds += Double(block.count) / max(sampleRate, 1)
        for frame in frames {
            let answer = detector.observe(frame)
            if answer != detection {
                let before = activeProfile.kind
                detection = answer
                if choice == .auto, choice.profile(detected: answer).kind != before { profileChanged(); return }
            }
            onFrame?(frame, analyzerStartSeconds + frame.time)
            meterDisplay = meter.update(estimate: frame.pitch, rms: frame.rms)
            tunerReading = frame.pitch.flatMap { tuner.reading(frequencyHz: $0.frequencyHz) }
        }
    }

    private func profileChanged() {
        let profile = choice.profile(detected: detection)
        guard profile.kind != activeProfile.kind || analyzer == nil else { return }
        activeProfile = profile
        applySettings()
        rebuildAnalyzer()
    }

    private func rebuildAnalyzer() {
        guard sampleRate > 0 else { return }
        activeProfile = choice.profile(detected: detection)
        let tuningToUse = AnalysisTuning.forTuner(lowestSoundingMidi: activeProfile.lowestSoundingMidi)
        // A source that gives less than the tuning's window is still served by the tuner setting.
        analyzerStartSeconds = audioSeconds
        analyzer = AudioAnalyzer(profile: activeProfile, sampleRate: sampleRate, tuning: tuning == .playAlong ? tuning : tuningToUse)
        meter.reset()
    }

    private func applySettings() {
        meter.referenceA4Hz = referenceA4Hz
        meter.calibrationCents = calibrationCents
        meter.transposition = activeProfile.transposition
        tuner.referenceA4Hz = referenceA4Hz
        tuner.calibrationCents = calibrationCents
        tuner.transposition = activeProfile.transposition
        tuner.targetSoundingMidi = tuningTargetMidi
    }
}
