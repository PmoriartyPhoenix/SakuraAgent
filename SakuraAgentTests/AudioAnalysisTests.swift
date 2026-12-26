import Foundation
import Testing
@testable import SakuraAgent

/// Generated sound for the analysis tests (no microphone needed).
enum SyntheticAudio {
    static let sampleRate = 44100.0

    /// One or more notes at once, each with a few harmonics; `oddOnly` mimics a clarinet's low register.
    static func tone(
        midis: [Double], seconds: Double, amplitude: Float = 0.3, harmonics: Int = 4, oddOnly: Bool = false,
        referenceA4Hz: Double = 440
    ) -> [Float] {
        let count = Int(seconds * sampleRate)
        var samples = [Float](repeating: 0, count: count)
        for midi in midis {
            let fundamental = PitchMath.frequency(forMidiNumber: midi, referenceA4Hz: referenceA4Hz)
            for harmonic in 1...harmonics where !(oddOnly && harmonic % 2 == 0) {
                let weight = amplitude / Float(harmonic) / Float(midis.count)
                for index in 0..<count {
                    samples[index] += weight * Float(sin(2 * .pi * fundamental * Double(harmonic) * Double(index) / sampleRate))
                }
            }
        }
        // A soft start and end (8 ms in, 25 ms out), like a real note; an abrupt cut would splash
        // sound across the whole spectrum and look like a new note.
        let fadeIn = min(count / 2, Int(0.008 * sampleRate))
        let fadeOut = min(count / 2, Int(0.025 * sampleRate))
        // Cosine-shaped fades have no sharp corner, so they spread almost no sound to other frequencies.
        for index in 0..<fadeIn { samples[index] *= Float(0.5 * (1 - cos(.pi * Double(index) / Double(fadeIn)))) }
        for index in 0..<fadeOut { samples[count - 1 - index] *= Float(0.5 * (1 - cos(.pi * Double(index) / Double(fadeOut)))) }
        return samples
    }

    static func silence(seconds: Double) -> [Float] { [Float](repeating: 0, count: Int(seconds * sampleRate)) }

    /// The same sound with the volume scaled by a gain per sample, for dips and swells.
    static func scaled(_ samples: [Float], by gain: Float) -> [Float] { samples.map { $0 * gain } }
}

struct AudioAnalysisTests {
    // MARK: Instrument profiles

    @Test func profilesCarryTheirRangesAndTransposition() {
        #expect(InstrumentProfile.piano.isPolyphonic)
        #expect(!InstrumentProfile.bFlatClarinet.isPolyphonic)
        #expect(InstrumentProfile.bFlatClarinet.transposition == .bFlatClarinet)
        #expect(InstrumentProfile.bFlatClarinet.containsSounding(midi: 50))
        #expect(!InstrumentProfile.bFlatClarinet.containsSounding(midi: 49))
        #expect(!InstrumentProfile.bFlatClarinet.containsSounding(midi: 95))
        #expect(InstrumentProfile.piano.containsSounding(midi: 21))
        #expect(InstrumentProfile.profile(for: .piano) == .piano)
        #expect(InstrumentProfile.all.count == InstrumentProfile.Kind.allCases.count)
        #expect(InstrumentProfile.bFlatClarinet.usesPitchChangeOnsets)
        #expect(!InstrumentProfile.piano.usesPitchChangeOnsets)
        #expect(InstrumentProfile.piano.id == .piano)
    }

    @Test func aProfilesTrackerStaysInsideItsRange() {
        let tracker = InstrumentProfile.bFlatClarinet.pitchTracker(sampleRate: 44100)
        #expect(tracker.minimumFrequencyHz < 147 && tracker.minimumFrequencyHz > 120)
        // B♭6 sounds at about 1865 Hz; the tracker allows a little above it.
        #expect(tracker.maximumFrequencyHz > 1860 && tracker.maximumFrequencyHz < 2100)
    }

    // MARK: Spectrum

    @Test func theSpectrumPeaksAtTheNoteFrequency() throws {
        let analyzer = try #require(SpectrumAnalyzer(sampleRate: 44100))
        let spectrum = analyzer.analyze(samples: SyntheticAudio.tone(midis: [69], seconds: 0.3, harmonics: 1))
        let peak = try #require(spectrum.peak(near: 440))
        #expect(abs(spectrum.frequency(ofBin: peak.bin) - 440) < spectrum.binWidthHz)
        #expect(spectrum.signalToNoise(near: 440) > 50)
        #expect(spectrum.signalToNoise(near: 1500) < 5)
    }

    @Test func badFrameSizesAreRejectedAndShortInputIsPadded() throws {
        #expect(SpectrumAnalyzer(frameSize: 1000, sampleRate: 44100) == nil)
        #expect(SpectrumAnalyzer(frameSize: 4096, sampleRate: 0) == nil)
        let analyzer = try #require(SpectrumAnalyzer(frameSize: 1024, sampleRate: 44100))
        let spectrum = analyzer.analyze(samples: [0.1, 0.2, 0.3])
        #expect(spectrum.magnitudes.count == 512)
    }

    @Test func oddHarmonicsShowAsAHighOddToEvenRatio() throws {
        let analyzer = try #require(SpectrumAnalyzer(sampleRate: 44100))
        let clarinetLike = analyzer.analyze(samples: SyntheticAudio.tone(midis: [62], seconds: 0.3, harmonics: 6, oddOnly: true))
        let pianoLike = analyzer.analyze(samples: SyntheticAudio.tone(midis: [62], seconds: 0.3, harmonics: 6))
        let fundamental = PitchMath.frequency(forMidiNumber: 62)
        #expect(clarinetLike.oddToEvenRatio(fundamentalHz: fundamental) > 5)
        #expect(pianoLike.oddToEvenRatio(fundamentalHz: fundamental) < 3)
    }

    @Test func aFlatSpectrumHasATinyNoiseFloorAndNoPeak() {
        let spectrum = Spectrum(magnitudes: [Float](repeating: 0, count: 8), binWidthHz: 10)
        #expect(spectrum.noiseFloor > 0)
        #expect(spectrum.peak(near: 0) == nil)
        #expect(spectrum.peak(near: 10_000) == nil)
    }

    // MARK: Expected notes

    @Test func aChordsNotesAreFoundAndAnAbsentNoteIsNot() throws {
        let analyzer = try #require(SpectrumAnalyzer(frameSize: 8192, sampleRate: 44100))
        let spectrum = analyzer.analyze(samples: SyntheticAudio.tone(midis: [60, 64, 67], seconds: 0.4))
        let detector = ExpectedNoteDetector()
        let evidence = detector.evaluate(expected: [60, 64, 67, 62], in: spectrum)
        #expect(evidence.map(\.isPresent) == [true, true, true, false])
        #expect(evidence[0].strength > 0.5)
    }

    @Test func anOctaveAboveALouderNoteIsNotMistakenForIt() throws {
        let analyzer = try #require(SpectrumAnalyzer(frameSize: 8192, sampleRate: 44100))
        let spectrum = analyzer.analyze(samples: SyntheticAudio.tone(midis: [60], seconds: 0.4))
        let detector = ExpectedNoteDetector()
        #expect(detector.evidence(for: 60, in: spectrum).isPresent)
        #expect(!detector.evidence(for: 72, in: spectrum).isPresent)
    }

    @Test func aWrongNoteInAChordIsReportedAsUnexpected() throws {
        let analyzer = try #require(SpectrumAnalyzer(frameSize: 8192, sampleRate: 44100))
        let spectrum = analyzer.analyze(samples: SyntheticAudio.tone(midis: [60, 64, 66], seconds: 0.4))
        let extras = ExpectedNoteDetector().unexpectedNotes(expected: [60, 64], in: spectrum)
        #expect(extras == [66])
        // With every note expected there is nothing extra.
        #expect(ExpectedNoteDetector().unexpectedNotes(expected: [60, 64, 66], in: spectrum).isEmpty)
    }

    @Test func calibrationShiftsWhereTheDetectorLooks() throws {
        // A piano sitting 30 cents flat: its C4 sounds at C4 minus 30 cents.
        let analyzer = try #require(SpectrumAnalyzer(frameSize: 8192, sampleRate: 44100))
        let spectrum = analyzer.analyze(samples: SyntheticAudio.tone(midis: [59.7], seconds: 0.4))
        let detector = ExpectedNoteDetector()
        #expect(detector.evidence(for: 60, in: spectrum, calibrationCents: -30).strength >= 0.5)
    }

    // MARK: Onsets and the analyzer

    private func onsets(profile: InstrumentProfile, audio: [Float]) throws -> [Onset] {
        var analyzer = try #require(AudioAnalyzer(profile: profile, sampleRate: SyntheticAudio.sampleRate))
        return analyzer.append(audio).compactMap(\.onset)
    }

    @Test func aPianoOnsetIsFoundWhenEachNoteStarts() throws {
        let audio = SyntheticAudio.silence(seconds: 0.3) + SyntheticAudio.tone(midis: [60], seconds: 0.5)
            + SyntheticAudio.silence(seconds: 0.3) + SyntheticAudio.tone(midis: [64], seconds: 0.5)
        let found = try onsets(profile: .piano, audio: audio)
        #expect(found.count == 2)
        #expect(abs((found.first?.time ?? 0) - 0.3) < 0.12)
        #expect(abs((found.last?.time ?? 0) - 1.1) < 0.12)
    }

    @Test func aSteadyToneHasOnlyOneOnset() throws {
        let found = try onsets(profile: .piano, audio: SyntheticAudio.silence(seconds: 0.2) + SyntheticAudio.tone(midis: [60], seconds: 1.0))
        #expect(found.count == 1)
    }

    @Test func aRepeatedPianoNoteAfterADipIsANewOnset() throws {
        let note = SyntheticAudio.tone(midis: [60], seconds: 0.4)
        let audio = SyntheticAudio.silence(seconds: 0.2) + note + SyntheticAudio.scaled(SyntheticAudio.tone(midis: [60], seconds: 0.08), by: 0.05) + note
        let found = try onsets(profile: .piano, audio: audio)
        #expect(found.count == 2)
    }

    @Test func aClarinetNoteChangeWithNoGapIsAnOnset() throws {
        let audio = SyntheticAudio.silence(seconds: 0.2) + SyntheticAudio.tone(midis: [69], seconds: 0.6, oddOnly: true)
            + SyntheticAudio.tone(midis: [71], seconds: 0.6, oddOnly: true)
        let found = try onsets(profile: .bFlatClarinet, audio: audio)
        #expect(found.count == 2)
        #expect(abs((found.last?.time ?? 0) - 0.8) < 0.2)
    }

    @Test func aReTonguedClarinetNoteIsAnOnset() throws {
        let note = SyntheticAudio.tone(midis: [69], seconds: 0.5, oddOnly: true)
        let dip = SyntheticAudio.scaled(SyntheticAudio.tone(midis: [69], seconds: 0.12, oddOnly: true), by: 0.1)
        let found = try onsets(profile: .bFlatClarinet, audio: SyntheticAudio.silence(seconds: 0.2) + note + dip + note)
        #expect(found.count == 2)
    }

    @Test func theAnalyzerReportsTheNoteAndCentsOfASteadyTone() throws {
        var analyzer = try #require(AudioAnalyzer(profile: .bFlatClarinet, sampleRate: SyntheticAudio.sampleRate))
        let frames = analyzer.append(SyntheticAudio.tone(midis: [69.2], seconds: 0.6, oddOnly: true))
        let last = try #require(frames.last)
        let note = try #require(last.nearestNote)
        #expect(note.midiNumber == 69)
        #expect(abs(note.centsOffset - 20) < 6)
        #expect(last.rms > 0.05)
        #expect(last.time > 0.5)
    }

    @Test func silenceGivesNoPitchAndTinyChunksStillWork() throws {
        var analyzer = try #require(AudioAnalyzer(profile: .piano, sampleRate: SyntheticAudio.sampleRate))
        var frames: [AnalysisFrame] = []
        let audio = SyntheticAudio.silence(seconds: 0.5)
        var index = 0
        while index < audio.count {
            frames += analyzer.append(Array(audio[index..<min(index + 300, audio.count)]))
            index += 300
        }
        #expect(!frames.isEmpty)
        #expect(frames.allSatisfy { $0.pitch == nil && $0.onset == nil })
        #expect(AudioAnalyzer(profile: .piano, sampleRate: 44100, hopSize: 0) == nil)
    }

    // MARK: Tempo

    @Test func steadyOnsetsGiveTheirTempo() throws {
        let tempo = try #require(TempoEstimator.estimate(onsetTimes: (0..<8).map { Double($0) * 0.5 }))
        #expect(abs(tempo.beatsPerMinute - 120) < 2)
        #expect(tempo.confidence > 0.8)
    }

    @Test func aSkippedNoteDoesNotChangeTheTempo() throws {
        let times = [0, 0.5, 1.0, 2.0, 2.5, 3.0, 3.5].map { Double($0) }
        let tempo = try #require(TempoEstimator.estimate(onsetTimes: times))
        #expect(abs(tempo.beatsPerMinute - 120) < 2)
    }

    @Test func tooFewOnsetsGiveNoTempo() {
        #expect(TempoEstimator.estimate(onsetTimes: [0, 0.5, 1.0]) == nil)
        #expect(TempoEstimator.estimate(onsetTimes: [0, 0.01, 0.02, 0.03]) == nil)
    }
}
