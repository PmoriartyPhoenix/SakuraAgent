import Testing
import Foundation
import AVFoundation
@testable import SakuraAgent

struct TranscriptionTests {
    /// Notes one after another, each `noteSeconds` long, then `gapSeconds` of silence (a steady beat).
    private func melody(_ midis: [Double], noteSeconds: Double = 0.5, gapSeconds: Double = 0.1, oddOnly: Bool = false) -> [Float] {
        var samples = SyntheticAudio.silence(seconds: 0.2)
        for midi in midis {
            samples += SyntheticAudio.tone(midis: [midi], seconds: noteSeconds, amplitude: 0.4, harmonics: 5, oddOnly: oddOnly)
            samples += SyntheticAudio.silence(seconds: gapSeconds)
        }
        return samples + SyntheticAudio.silence(seconds: 0.3)
    }

    private func allNotes(in score: MusicScore) -> [MusicNote] {
        score.parts.flatMap(\.measures).flatMap(\.notes)
    }

    // MARK: Pitches

    @Test func detectsASingleNote() throws {
        let analyzer = try #require(SpectrumAnalyzer(frameSize: 8192, sampleRate: SyntheticAudio.sampleRate))
        let spectrum = analyzer.analyze(samples: SyntheticAudio.tone(midis: [69], seconds: 0.5, harmonics: 4))
        let found = PolyphonicPitchDetector().detect(in: spectrum)
        #expect(found.map(\.midiNumber) == [69])
    }

    @Test func detectsAChordWithoutAddingHarmonics() throws {
        let analyzer = try #require(SpectrumAnalyzer(frameSize: 8192, sampleRate: SyntheticAudio.sampleRate))
        let spectrum = analyzer.analyze(samples: SyntheticAudio.tone(midis: [48, 64, 69], seconds: 0.5, harmonics: 4))
        let found = Set(PolyphonicPitchDetector().detect(in: spectrum).map(\.midiNumber))
        #expect(found == [48, 64, 69])
    }

    @Test func silenceHasNoNotes() throws {
        let analyzer = try #require(SpectrumAnalyzer(frameSize: 8192, sampleRate: SyntheticAudio.sampleRate))
        let found = PolyphonicPitchDetector().detect(in: analyzer.analyze(samples: SyntheticAudio.silence(seconds: 0.5)))
        #expect(found.isEmpty)
    }

    // MARK: Note builder

    @Test func shortDropoutsAreBridged() {
        let frames = (0..<20).map { index in
            TranscriptionFrame(time: Double(index) * 0.02, pitches: index == 8 ? [] : [DetectedPitch(midiNumber: 60, magnitude: 1)])
        }
        let notes = TranscriptionNoteBuilder().notes(from: frames)
        #expect(notes.count == 1)
        #expect(notes.first?.midiNumber == 60)
    }

    @Test func aSuddenJumpInStrengthStartsANewNote() {
        let frames = (0..<20).map { index in
            TranscriptionFrame(time: Double(index) * 0.02, pitches: [DetectedPitch(midiNumber: 60, magnitude: index < 10 ? 1 : 3)])
        }
        let notes = TranscriptionNoteBuilder().notes(from: frames)
        #expect(notes.count == 2)
        #expect(notes[0].end == notes[1].start)
    }

    @Test func blipsShorterThanTheMinimumAreDropped() {
        let frames = [TranscriptionFrame(time: 0, pitches: [DetectedPitch(midiNumber: 60, magnitude: 1)]),
                      TranscriptionFrame(time: 0.02, pitches: [])]
        #expect(TranscriptionNoteBuilder().notes(from: frames).isEmpty)
    }

    // MARK: Key and meter

    @Test func keyIsFoundFromTheNotesUsed() {
        let cMajor = [60, 62, 64, 65, 67, 69, 71, 72, 60, 64, 67, 60].map { (midiNumber: $0, duration: 1.0) }
        #expect(KeyEstimator.keyFifths(for: cMajor) == 0)
        let gMajor = [67, 69, 71, 72, 74, 76, 78, 79, 67, 71, 74, 67].map { (midiNumber: $0, duration: 1.0) }
        #expect(KeyEstimator.keyFifths(for: gMajor) == 1)
        let dMinor = [62, 64, 65, 67, 69, 70, 69, 67, 65, 64, 62, 62, 69, 62].map { (midiNumber: $0, duration: 1.0) }
        #expect(KeyEstimator.keyFifths(for: dMinor) == -1)
        #expect(KeyEstimator.keyFifths(for: []) == 0)
    }

    @Test func evenBeatsDefaultToFourFour() {
        let notes = (0..<16).map { (startBeat: Double($0), lengthBeats: 1.0, midiNumber: 64) }
        #expect(MeterEstimator.estimate(notes: notes) == EstimatedMeter(beatsPerMeasure: 4, pickupBeats: 0))
    }

    @Test func aLowLongNoteEveryThreeBeatsMeansThreeFour() {
        var notes: [(startBeat: Double, lengthBeats: Double, midiNumber: Int)] = []
        for beat in 0..<18 {
            notes.append(beat % 3 == 0 ? (Double(beat), 3.0, 48) : (Double(beat), 1.0, 72))
        }
        #expect(MeterEstimator.estimate(notes: notes).beatsPerMeasure == 3)
        #expect(MeterEstimator.estimate(notes: notes).pickupBeats == 0)
    }

    @Test func aShortRunBeforeTheFirstHeavyBeatIsAPickup() {
        var notes: [(startBeat: Double, lengthBeats: Double, midiNumber: Int)] = []
        for beat in 0..<20 {
            notes.append((beat - 1) % 4 == 0 ? (Double(beat), 2.0, 48) : (Double(beat), 1.0, 72))
        }
        let meter = MeterEstimator.estimate(notes: notes)
        #expect(meter.beatsPerMeasure == 4)
        #expect(meter.pickupBeats == 1)
    }

    @Test func tooFewNotesFallBackToFourFour() {
        let notes = (0..<3).map { (startBeat: Double($0), lengthBeats: 1.0, midiNumber: 60) }
        #expect(MeterEstimator.estimate(notes: notes) == EstimatedMeter(beatsPerMeasure: 4, pickupBeats: 0))
    }

    // MARK: Whole pipeline

    @Test func aPianoMelodyBecomesTheRightNotesInTime() throws {
        let midis: [Double] = [60, 62, 64, 65, 67, 65, 64, 62, 60, 64, 67, 72]
        var pipeline = TranscriptionPipeline()
        pipeline.choice = .piano
        let result = try pipeline.transcribe(samples: melody(midis), sampleRate: SyntheticAudio.sampleRate, title: "Test")
        let notes = allNotes(in: result.score).filter { !$0.isRest }
        #expect(notes.map { $0.pitch?.midiNumber } == midis.map { Int($0) })
        #expect(result.instrument == .piano)
        #expect(abs(result.beatsPerMinute - 100) <= 6 || abs(result.beatsPerMinute - 50) <= 3 || abs(result.beatsPerMinute - 200) <= 12)
        #expect(result.keyFifths == 0)
    }

    @Test func autoRecognisesAClarinetLineAndWritesItInItsOwnPitch() throws {
        let sounding: [Double] = [62, 64, 66, 67, 69, 67, 66, 64, 62, 66, 69, 74]
        let result = try TranscriptionPipeline().transcribe(
            samples: melody(sounding, oddOnly: true), sampleRate: SyntheticAudio.sampleRate, title: "Line"
        )
        #expect(result.instrument == .bFlatClarinet)
        #expect(result.score.parts.allSatisfy { $0.transposeSemitones == -2 })
        let written = allNotes(in: result.score).filter { !$0.isRest }.compactMap { $0.pitch?.midiNumber }
        #expect(written == sounding.map { Int($0) + 2 })
        // D major sounds, E major is written: four sharps.
        #expect(result.keyFifths == 4)
    }

    @Test func chordsAndABassLineUseTwoStaves() throws {
        var samples = SyntheticAudio.silence(seconds: 0.2)
        for bass in [48.0, 43, 45, 41] {
            samples += SyntheticAudio.tone(midis: [bass, 64, 67], seconds: 1.0, amplitude: 0.4, harmonics: 4)
            samples += SyntheticAudio.silence(seconds: 0.2)
        }
        samples += SyntheticAudio.silence(seconds: 0.3)
        var pipeline = TranscriptionPipeline()
        pipeline.choice = .piano
        let result = try pipeline.transcribe(samples: samples, sampleRate: SyntheticAudio.sampleRate, title: "Chords")
        #expect(result.score.parts.first?.staffCount == 2)
        let pitches = Set(allNotes(in: result.score).compactMap { $0.pitch?.midiNumber })
        #expect(pitches.isSuperset(of: [48, 64, 67]))
    }

    @Test func tooShortAndSilentRecordingsSayWhy() {
        let pipeline = TranscriptionPipeline()
        #expect(throws: TranscriptionError.tooShort) {
            try pipeline.transcribe(samples: SyntheticAudio.silence(seconds: 0.5), sampleRate: SyntheticAudio.sampleRate, title: "x")
        }
        #expect(throws: TranscriptionError.noSound) {
            try pipeline.transcribe(samples: SyntheticAudio.silence(seconds: 2), sampleRate: SyntheticAudio.sampleRate, title: "x")
        }
    }

    // MARK: Reading audio files

    @Test func readsAnAudioFileAsMono() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("transcription-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44100, channels: 2, interleaved: false))
        let frames = AVAudioFrameCount(44100)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        for index in 0..<Int(frames) {
            buffer.floatChannelData?[0][index] = 0.5
            buffer.floatChannelData?[1][index] = 0.1
        }
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            try file.write(from: buffer)
        }
        let read = try AudioFileSamples.read(from: url)
        #expect(read.sampleRate == 44100)
        #expect(read.samples.count == 44100)
        #expect(abs(read.samples[100] - 0.3) < 0.01)
    }

    @Test func aMissingFileCannotBeRead() {
        #expect(throws: AudioFileReadError.couldNotOpen) {
            try AudioFileSamples.read(from: URL(fileURLWithPath: "/nonexistent/none.wav"))
        }
    }
}
