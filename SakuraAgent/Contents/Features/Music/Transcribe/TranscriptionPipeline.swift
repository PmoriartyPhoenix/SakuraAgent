import Foundation
import Accelerate

nonisolated enum TranscriptionError: Error, Equatable {
    /// Under about a second of sound.
    case tooShort
    /// Nothing loud enough to be music.
    case noSound
    /// Sound, but no notes could be made out.
    case noNotes
}

nonisolated struct TranscriptionResult: Sendable {
    let score: MusicScore
    /// The instrument used, whether chosen or worked out.
    let instrument: InstrumentProfile.Kind
    let beatsPerMinute: Double
    let beatsPerMeasure: Int
    let keyFifths: Int
    let noteCount: Int
}

/// Turns a recording into a score entirely on this Mac: it finds the notes in each short stretch of sound,
/// joins them into notes with start and end times, works out the tempo, the beats per measure and the key,
/// then lets `MIDIScoreBuilder` quantize them into measures, staves, chords and ties. Nothing is sent anywhere.
nonisolated struct TranscriptionPipeline: Sendable {
    var choice = InstrumentChoice.auto
    /// Used when the notes do not line up with any steady beat clearly enough to measure.
    var fallbackBeatsPerMinute = 100.0
    var minimumTempoConfidence = 0.35

    static let frameSize = 8192
    static let hopSize = 1024
    private static let ticksPerQuarter = 480
    /// A window quieter than this share of the loudest one is silence.
    private static let silenceShare: Float = 0.03

    init() {}

    /// - Parameter progress: called now and then with 0...1.
    func transcribe(
        samples: [Float], sampleRate: Double, title: String, progress: (@Sendable (Double) -> Void)? = nil
    ) throws -> TranscriptionResult {
        guard sampleRate > 0, Double(samples.count) / sampleRate >= 1 else { throw TranscriptionError.tooShort }
        guard let analyzer = SpectrumAnalyzer(frameSize: Self.frameSize, sampleRate: sampleRate) else { throw TranscriptionError.tooShort }

        // Zero padding at the end lets the last notes be seen with a full window.
        let padded = samples + [Float](repeating: 0, count: Self.frameSize / 2)
        let positions = Array(stride(from: Self.hopSize, through: padded.count, by: Self.hopSize))

        let levels = positions.map { windowRMS(padded, end: $0) }
        guard let loudest = levels.max(), loudest > 1e-4 else { throw TranscriptionError.noSound }
        let silenceLevel = loudest * Self.silenceShare

        var detector = PolyphonicPitchDetector()
        var frames: [TranscriptionFrame] = []
        var oddToEvenRatios: [Float] = []
        var soundFrames = 0
        for (index, end) in positions.enumerated() {
            try Task.checkCancellation()
            if index.isMultiple(of: 128) { progress?(Double(index) / Double(positions.count)) }
            let time = (Double(end) - Double(Self.frameSize) / 2) / sampleRate
            guard levels[index] >= silenceLevel else {
                frames.append(TranscriptionFrame(time: time, pitches: []))
                continue
            }
            let spectrum = analyzer.analyze(samples: Array(padded[max(0, end - Self.frameSize)..<end]))
            let pitches = detector.detect(in: spectrum)
            frames.append(TranscriptionFrame(time: time, pitches: pitches))
            soundFrames += 1
            if pitches.count == 1 {
                let frequency = PitchMath.frequency(forMidiNumber: Double(pitches[0].midiNumber), referenceA4Hz: detector.referenceA4Hz)
                oddToEvenRatios.append(min(spectrum.oddToEvenRatio(fundamentalHz: frequency), 20))
            }
        }
        progress?(1)
        guard soundFrames > 0 else { throw TranscriptionError.noSound }

        var builder = TranscriptionNoteBuilder()
        // The window sees a note starting about a quarter window early and ending a quarter window late.
        builder.edgeCorrectionSeconds = 0.25 * Double(Self.frameSize) / sampleRate
        let profile = chooseProfile(
            notes: builder.notes(from: frames), oddToEvenRatios: oddToEvenRatios
        )
        let singleLine = !profile.isPolyphonic
        let usable = frames.map { frame -> TranscriptionFrame in
            var pitches = frame.pitches.filter { profile.kind == .piano ? $0.midiNumber >= 21 : profile.containsSounding(midi: $0.midiNumber) }
            if singleLine { pitches = Array(pitches.prefix(1)) }
            return TranscriptionFrame(time: frame.time, pitches: pitches)
        }

        let heard = builder.notes(from: usable)
        guard let firstStart = heard.map(\.start).min() else { throw TranscriptionError.noNotes }

        // A B♭ clarinet is written a major second above it sounds.
        let writtenOffset = profile.kind == .bFlatClarinet ? 2 : 0
        let notes = heard.map { TranscribedNote(midiNumber: $0.midiNumber + writtenOffset, start: $0.start - firstStart, end: $0.end - firstStart) }

        let beatsPerMinute = estimateTempo(starts: notes.map(\.start))
        let secondsPerBeat = 60 / beatsPerMinute
        let meter = MeterEstimator.estimate(notes: notes.map {
            (startBeat: $0.start / secondsPerBeat, lengthBeats: ($0.end - $0.start) / secondsPerBeat, midiNumber: $0.midiNumber)
        })
        let keyFifths = KeyEstimator.keyFifths(for: notes.map { (midiNumber: $0.midiNumber, duration: $0.end - $0.start) })

        func ticks(_ seconds: Double) -> Int { Int((seconds / secondsPerBeat * Double(Self.ticksPerQuarter)).rounded()) }
        let content = MIDIFileContent(
            ticksPerQuarterNote: Self.ticksPerQuarter,
            notes: notes.map { MIDINoteSpan(startTick: ticks($0.start), endTick: ticks($0.end), midiNumber: $0.midiNumber) },
            tempoBeatsPerMinute: beatsPerMinute, beatsPerMeasure: meter.beatsPerMeasure, beatUnit: 4,
            keyFifths: keyFifths, title: title
        )
        var score = try MIDIScoreBuilder.buildScore(from: content, fallbackTitle: title, pickupQuarterNotes: Double(meter.pickupBeats))
        if profile.kind == .bFlatClarinet {
            for index in score.parts.indices {
                score.parts[index].transposeSemitones = -2
                score.parts[index].name = InstrumentProfile.bFlatClarinet.displayName
            }
        }
        return TranscriptionResult(
            score: score, instrument: profile.kind, beatsPerMinute: beatsPerMinute,
            beatsPerMeasure: meter.beatsPerMeasure, keyFifths: keyFifths, noteCount: notes.count
        )
    }

    // MARK: Steps

    private func windowRMS(_ samples: [Float], end: Int) -> Float {
        let start = max(0, end - Self.frameSize)
        guard end > start else { return 0 }
        return samples[start..<end].withUnsafeBufferPointer { buffer in
            var result: Float = 0
            vDSP_rmsqv(buffer.baseAddress!, 1, &result, vDSP_Length(buffer.count))
            return result
        }
    }

    /// A manual choice always wins. Auto says piano when several notes sound together or notes go beyond a
    /// clarinet's reach, clarinet when it hears one steady line with mostly odd harmonics, and piano otherwise.
    private func chooseProfile(notes: [TranscribedNote], oddToEvenRatios: [Float]) -> InstrumentProfile {
        switch choice {
        case .piano: return .piano
        case .clarinet: return .bFlatClarinet
        case .other: return .generic
        case .auto:
            let outside = notes.filter { !InstrumentProfile.bFlatClarinet.containsSounding(midi: $0.midiNumber) }.count
            let outsideShare = notes.isEmpty ? 0 : Double(outside) / Double(notes.count)
            if Self.overlapShare(of: notes) > 0.2 || outsideShare > 0.1 { return .piano }
            let meanRatio = oddToEvenRatios.isEmpty ? 1 : Double(oddToEvenRatios.reduce(0, +)) / Double(oddToEvenRatios.count)
            return meanRatio >= 3.5 ? .bFlatClarinet : .piano
        }
    }

    /// The share of the time anything sounds during which two or more notes sound together.
    static func overlapShare(of notes: [TranscribedNote]) -> Double {
        var changes: [(time: Double, delta: Int)] = []
        for note in notes { changes += [(note.start, 1), (note.end, -1)] }
        changes.sort { ($0.time, $0.delta) < ($1.time, $1.delta) }
        var active = 0, sounding = 0.0, together = 0.0, last = 0.0
        for change in changes {
            if active >= 1 { sounding += change.time - last }
            if active >= 2 { together += change.time - last }
            active += change.delta
            last = change.time
        }
        return sounding > 0 ? together / sounding : 0
    }

    private func estimateTempo(starts: [Double]) -> Double {
        // Notes struck together count once.
        var onsets: [Double] = []
        for start in starts.sorted() where onsets.last.map({ start - $0 > 0.05 }) ?? true { onsets.append(start) }
        guard let estimate = TempoEstimator.estimate(onsetTimes: onsets), estimate.confidence >= minimumTempoConfidence else {
            return fallbackBeatsPerMinute
        }
        return estimate.beatsPerMinute.rounded()
    }
}
