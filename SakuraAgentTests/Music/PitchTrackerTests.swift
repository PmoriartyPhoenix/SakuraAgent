import Testing
import Foundation
@testable import SakuraAgent

struct PitchTrackerTests {
    private let sampleRate = 44_100.0

    /// A tone made of harmonics: `harmonicAmplitudes[0]` is the fundamental,
    /// `[1]` the 2nd harmonic, and so on.
    private func tone(frequency: Double, harmonicAmplitudes: [Double] = [1], frameLength: Int = 4096, amplitude: Double = 0.4) -> [Float] {
        (0..<frameLength).map { index in
            let time = Double(index) / sampleRate
            var value = 0.0
            for (harmonicIndex, harmonicAmplitude) in harmonicAmplitudes.enumerated() {
                value += harmonicAmplitude * sin(2 * .pi * frequency * Double(harmonicIndex + 1) * time)
            }
            return Float(amplitude * value)
        }
    }

    private func centsError(_ estimate: PitchEstimate?, expected: Double) -> Double {
        guard let estimate else { return .infinity }
        return abs(PitchMath.cents(from: expected, to: estimate.frequencyHz))
    }

    @Test func detectsConcertAWithinTwoCents() {
        let tracker = PitchTracker(sampleRate: sampleRate)
        let estimate = tracker.estimate(samples: tone(frequency: 440))
        #expect(centsError(estimate, expected: 440) < 2)
        #expect((estimate?.confidence ?? 0) > 0.9)
    }

    @Test func detectsNotesAcrossTheClarinetAndPianoRange() {
        let tracker = PitchTracker(sampleRate: sampleRate)
        // C2 up to C7, a semitone at a time.
        for midi in 36...96 {
            let frequency = PitchMath.frequency(forMidiNumber: Double(midi))
            let estimate = tracker.estimate(samples: tone(frequency: frequency, frameLength: 8192))
            #expect(centsError(estimate, expected: frequency) < 5, "midi \(midi)")
        }
    }

    @Test func detectsALowPianoNote() {
        let tracker = PitchTracker(sampleRate: sampleRate, minimumFrequencyHz: 40)
        let estimate = tracker.estimate(samples: tone(frequency: 55, frameLength: 8192))
        #expect(centsError(estimate, expected: 55) < 5)
    }

    @Test func reportsAFlatNoteAsFlat() {
        let tracker = PitchTracker(sampleRate: sampleRate)
        let flatA = 440 * pow(2, -20.0 / 1200)
        let estimate = tracker.estimate(samples: tone(frequency: flatA))
        let reading = estimate.flatMap { PitchMath.nearestNote(forFrequency: $0.frequencyHz) }
        #expect(reading?.midiNumber == 69)
        #expect(abs((reading?.centsOffset ?? 0) - (-20)) < 2)
    }

    @Test func clarinetLikeOddHarmonicsStillGiveTheFundamental() {
        let tracker = PitchTracker(sampleRate: sampleRate)
        // Sounding B♭3 (about 233 Hz) with strong odd and almost no even harmonics.
        let frequency = PitchMath.frequency(forMidiNumber: 58)
        let estimate = tracker.estimate(samples: tone(frequency: frequency, harmonicAmplitudes: [1, 0, 0.6, 0, 0.35, 0, 0.2]))
        #expect(centsError(estimate, expected: frequency) < 5)
    }

    @Test func aStrongSecondHarmonicIsNotMistakenForTheFundamental() {
        let tracker = PitchTracker(sampleRate: sampleRate)
        let frequency = 220.0
        let estimate = tracker.estimate(samples: tone(frequency: frequency, harmonicAmplitudes: [0.7, 1.0, 0.5]))
        #expect(centsError(estimate, expected: frequency) < 5)
    }

    @Test func silenceGivesNoPitch() {
        let tracker = PitchTracker(sampleRate: sampleRate)
        #expect(tracker.estimate(samples: [Float](repeating: 0, count: 4096)) == nil)
    }

    @Test func aVeryQuietToneIsTreatedAsSilence() {
        let tracker = PitchTracker(sampleRate: sampleRate)
        #expect(tracker.estimate(samples: tone(frequency: 440, amplitude: 0.0005)) == nil)
    }

    @Test func noiseGivesNoPitch() {
        let tracker = PitchTracker(sampleRate: sampleRate)
        var seed: UInt64 = 12_345
        let noise: [Float] = (0..<4096).map { _ in
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(Double(seed >> 11) / Double(1 << 53) - 0.5) * 0.8
        }
        #expect(tracker.estimate(samples: noise) == nil)
    }

    @Test func aFrameTooShortForTheLowestFrequencyGivesNoPitch() {
        let tracker = PitchTracker(sampleRate: sampleRate)
        #expect(tracker.estimate(samples: tone(frequency: 440, frameLength: 300)) == nil)
    }

    @Test func invalidConfigurationGivesNoPitch() {
        let samples = tone(frequency: 440)
        #expect(PitchTracker(sampleRate: 0).estimate(samples: samples) == nil)
        #expect(PitchTracker(sampleRate: sampleRate, minimumFrequencyHz: 500, maximumFrequencyHz: 400).estimate(samples: samples) == nil)
    }
}
