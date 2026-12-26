import Foundation
import Accelerate

/// What the analyzer heard in one hop of audio.
nonisolated struct AnalysisFrame: Sendable {
    /// Seconds since the analyzer started, at the end of the frame.
    let time: Double
    let rms: Float
    /// The single strongest pitch, when there is one steady enough to trust.
    let pitch: PitchEstimate?
    /// That pitch as the nearest note (sounding pitch, with the instrument's calibration removed).
    let nearestNote: NoteReading?
    let spectrum: Spectrum
    let onset: Onset?
}

/// Turns a stream of microphone samples into analysis frames: a sliding window moved forward by a
/// small hop, with pitch, spectrum and onsets worked out for each. Pure and synchronous so it can be
/// tested with generated sound; `MicrophoneCapture` feeds it live.
nonisolated struct AudioAnalyzer {
    let profile: InstrumentProfile
    let sampleRate: Double
    let frameSize: Int
    let hopSize: Int
    var referenceA4Hz: Double
    var calibrationCents: Double
    /// Pitches below this confidence are ignored.
    var minimumPitchConfidence = 0.6

    private let spectrumAnalyzer: SpectrumAnalyzer
    private let pitchTracker: PitchTracker
    private var window: [Float] = []
    private var samplesSinceLastFrame = 0
    private var totalSamples = 0
    private var fluxDetector = SpectralFluxOnsetDetector()
    private var pitchDetector = PitchChangeOnsetDetector()

    /// Uses one of the ready-made FFT settings (`.playAlong`, `.tuner`, `.lowPiano`).
    init?(
        profile: InstrumentProfile, sampleRate: Double, tuning: AnalysisTuning,
        referenceA4Hz: Double = PitchMath.defaultReferenceA4Hz, calibrationCents: Double = 0
    ) {
        self.init(
            profile: profile, sampleRate: sampleRate, frameSize: tuning.frameSize, hopSize: tuning.hopSize,
            referenceA4Hz: referenceA4Hz, calibrationCents: calibrationCents
        )
    }

    init?(
        profile: InstrumentProfile, sampleRate: Double, frameSize: Int = 4096, hopSize: Int = 512,
        referenceA4Hz: Double = PitchMath.defaultReferenceA4Hz, calibrationCents: Double = 0
    ) {
        guard hopSize > 0, let analyzer = SpectrumAnalyzer(frameSize: frameSize, sampleRate: sampleRate) else { return nil }
        self.profile = profile
        self.sampleRate = sampleRate
        self.frameSize = frameSize
        self.hopSize = hopSize
        self.referenceA4Hz = referenceA4Hz
        self.calibrationCents = calibrationCents
        self.spectrumAnalyzer = analyzer
        self.pitchTracker = profile.pitchTracker(sampleRate: sampleRate, referenceA4Hz: referenceA4Hz)
    }

    /// Adds new samples and returns a frame for every hop completed.
    mutating func append(_ samples: [Float]) -> [AnalysisFrame] {
        var frames: [AnalysisFrame] = []
        var index = 0
        // Work in pieces of at most one hop, so the window is trimmed once per hop, not per sample.
        while index < samples.count {
            let take = min(hopSize - samplesSinceLastFrame, samples.count - index)
            window.append(contentsOf: samples[index..<(index + take)])
            totalSamples += take
            samplesSinceLastFrame += take
            index += take
            if window.count > frameSize { window.removeFirst(window.count - frameSize) }
            if samplesSinceLastFrame >= hopSize {
                samplesSinceLastFrame = 0
                if window.count == frameSize { frames.append(makeFrame()) }
            }
        }
        return frames
    }

    private mutating func makeFrame() -> AnalysisFrame {
        let time = Double(totalSamples) / sampleRate
        var rms: Float = 0
        vDSP_rmsqv(window, 1, &rms, vDSP_Length(window.count))
        let spectrum = spectrumAnalyzer.analyze(samples: window)

        // Single-line instruments use a shorter window for pitch (about 46 ms) when quick response
        // matters, so the frames spent changing from one note to the next are fewer. The piano, and
        // the long-window tuner settings, use the whole window for the finest pitch.
        let useShortPitchWindow = profile.kind != .piano && frameSize < 8192
        let pitchSamples = useShortPitchWindow ? Array(window.suffix(min(frameSize, 2048))) : window
        var pitch: PitchEstimate?
        if let found = pitchTracker.estimate(samples: pitchSamples) {
            // Cross-check against the spectrum: refines the frequency and catches octave errors.
            let verified = PitchVerifier.verify(
                found, in: spectrum, minimumHz: pitchTracker.minimumFrequencyHz, maximumHz: pitchTracker.maximumFrequencyHz
            )
            pitch = PitchEstimate(frequencyHz: verified.frequencyHz, confidence: verified.confidence)
        }
        if let found = pitch, found.confidence < minimumPitchConfidence { pitch = nil }
        let note = pitch.flatMap {
            PitchMath.nearestNote(forFrequency: $0.frequencyHz, referenceA4Hz: referenceA4Hz, calibrationCents: calibrationCents)
        }

        let onset: Onset?
        if profile.usesPitchChangeOnsets {
            onset = pitchDetector.process(midi: note?.midiNumber, rms: rms, time: time)
        } else {
            onset = fluxDetector.process(spectrum: spectrum, time: time)
        }
        return AnalysisFrame(time: time, rms: rms, pitch: pitch, nearestNote: note, spectrum: spectrum, onset: onset)
    }
}
