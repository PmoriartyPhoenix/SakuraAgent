import Foundation
import Testing
@testable import SakuraAgent

struct TunerAndMeterTests {
    // MARK: Note names and registers

    @Test func noteNamesUseFlatsAndOctaves() {
        #expect(MusicNoteName.name(midi: 60) == "C4")
        #expect(MusicNoteName.name(midi: 69) == "A4")
        #expect(MusicNoteName.name(midi: 70) == "B♭4")
        #expect(MusicNoteName.name(midi: 70, preferFlats: false) == "A♯4")
        #expect(MusicNoteName.name(midi: 66) == "F♯4")
        #expect(MusicNoteName.name(midi: 60, includeOctave: false) == "C")
        #expect(MusicNoteName.name(midi: 21) == "A0")
        #expect(MusicNoteName.name(midi: 11) == "B-1")
    }

    @Test func clarinetRegistersFollowTheWrittenNote() {
        #expect(ClarinetRegister.register(forWrittenMidi: 52) == .chalumeau)
        #expect(ClarinetRegister.register(forWrittenMidi: 66) == .chalumeau)
        #expect(ClarinetRegister.register(forWrittenMidi: 67) == .throat)
        #expect(ClarinetRegister.register(forWrittenMidi: 71) == .clarion)
        #expect(ClarinetRegister.register(forWrittenMidi: 85) == .altissimo)
        #expect(ClarinetRegister.register(forWrittenMidi: 40) == nil)
        for register in ClarinetRegister.allCases {
            #expect(!register.displayName.isEmpty && !register.tip.isEmpty)
        }
    }

    // MARK: Tuner

    @Test func aPerfectA4IsInTune() throws {
        let reading = try #require(TunerModel().reading(frequencyHz: 440))
        #expect(reading.soundingMidi == 69)
        #expect(reading.soundingName == "A4")
        #expect(reading.writtenName == nil)
        #expect(abs(reading.centsOffset) < 0.01)
        #expect(reading.state == .inTune)
    }

    @Test func sharpAndFlatAreReportedWithCents() throws {
        let model = TunerModel()
        let sharp = try #require(model.reading(frequencyHz: PitchMath.frequency(forMidiNumber: 69.2)))
        #expect(sharp.state == .sharp)
        #expect(abs(sharp.centsOffset - 20) < 0.1)
        let flat = try #require(model.reading(frequencyHz: PitchMath.frequency(forMidiNumber: 68.85)))
        #expect(flat.state == .flat)
        #expect(flat.soundingMidi == 69)
        #expect(model.reading(frequencyHz: 0) == nil)
    }

    @Test func aClarinetShowsTheWrittenNoteToo() throws {
        var model = TunerModel()
        model.transposition = .bFlatClarinet
        // Sounding B♭4 is written C5.
        let reading = try #require(model.reading(frequencyHz: PitchMath.frequency(forMidiNumber: 70)))
        #expect(reading.soundingName == "B♭4")
        #expect(reading.writtenName == "C5")
    }

    @Test func theReferencePitchIsLimitedAndUsed() throws {
        var model = TunerModel()
        model.referenceA4Hz = 460
        #expect(model.referenceA4Hz == 450)
        model.referenceA4Hz = 420
        #expect(model.referenceA4Hz == 430)
        model.referenceA4Hz = 442
        let reading = try #require(model.reading(frequencyHz: 442))
        #expect(abs(reading.centsOffset) < 0.01)
    }

    @Test func calibrationRemovesAKnownOffset() throws {
        var model = TunerModel()
        model.calibrationCents = -20
        // A piano 20 cents flat: its A4 sounds 20 cents low, and should read as in tune.
        let reading = try #require(model.reading(frequencyHz: PitchMath.frequency(forMidiNumber: 68.8)))
        #expect(reading.state == .inTune)
    }

    @Test func aTuningTargetIsUsedWithinASemitone() throws {
        var model = TunerModel()
        model.targetSoundingMidi = ClarinetTuningTarget.concertBFlat.soundingMidi
        let near = try #require(model.reading(frequencyHz: PitchMath.frequency(forMidiNumber: 69.4)))
        #expect(near.soundingMidi == 70)
        #expect(abs(near.centsOffset + 60) < 0.1)
        // More than a semitone from the target, the note actually heard is shown.
        let far = try #require(model.reading(frequencyHz: PitchMath.frequency(forMidiNumber: 65)))
        #expect(far.soundingMidi == 65)
        #expect(ClarinetTuningTarget.concertA.soundingMidi == 69)
        for target in ClarinetTuningTarget.allCases { #expect(!target.displayName.isEmpty) }
    }

    @Test func onlyAClarinetGetsBarrelAdvice() throws {
        let model = TunerModel()
        let sharp = try #require(model.reading(frequencyHz: PitchMath.frequency(forMidiNumber: 69.3)))
        let flat = try #require(model.reading(frequencyHz: PitchMath.frequency(forMidiNumber: 68.7)))
        let inTune = try #require(model.reading(frequencyHz: 440))
        #expect(TunerModel.advice(for: sharp, instrument: .piano) == nil)
        let advice = [sharp, flat, inTune].compactMap { TunerModel.advice(for: $0, instrument: .bFlatClarinet) }
        #expect(advice.count == 3)
        #expect(Set(advice).count == 3)
    }

    // MARK: Reference tone

    @Test func theReferenceToneFadesInAtTheRightFrequencyAndStopsQuietly() {
        var tone = ReferenceToneGenerator(sampleRate: 44100, frequencyHz: 441)
        #expect(tone.samples(count: 100).allSatisfy { $0 == 0 })   // off: silent
        tone.isOn = true
        let samples = tone.samples(count: 44100)
        #expect(abs(samples[0]) < 0.01)                              // starts from silence, no click
        #expect(samples.max() ?? 0 <= 0.25 + 0.001)
        // 441 Hz for one second crosses zero upward 441 times.
        let upwardCrossings = zip(samples, samples.dropFirst()).filter { $0 < 0 && $1 >= 0 }.count
        #expect(abs(upwardCrossings - 441) <= 2)
        tone.isOn = false
        _ = tone.samples(count: 2000)
        #expect(tone.samples(count: 100).allSatisfy { $0 == 0 })
    }

    // MARK: Calibration store and the tune prompt

    @MainActor
    @Test func calibrationIsKeptWithinLimitsAndCanBeReset() {
        let store = TuningCalibrationStore()
        #expect(!store.isActive)
        store.calibrate(measuredCents: -18)
        #expect(store.offsetCents == -18 && store.isActive)
        store.calibrate(measuredCents: 400)
        #expect(store.offsetCents == TuningCalibrationStore.maximumOffsetCents)
        store.reset()
        #expect(store.offsetCents == 0 && !store.isActive)
    }

    @Test func theTunePromptShowsOncePerSessionForLivePlayingOnly() {
        var policy = TunePromptPolicy()
        #expect(!policy.shouldShowPrompt(for: .audioFile))
        #expect(policy.shouldShowPrompt(for: .livePlaying))
        policy.markHandled()
        #expect(!policy.shouldShowPrompt(for: .livePlaying))
        // A new session (a new policy) asks again, and the setting turns it off.
        #expect(TunePromptPolicy().shouldShowPrompt(for: .livePlaying))
        #expect(!TunePromptPolicy(isEnabledInSettings: false).shouldShowPrompt(for: .livePlaying))
    }

    // MARK: Pitch Meter

    private func estimate(_ midi: Double, confidence: Double = 0.95) -> PitchEstimate {
        PitchEstimate(frequencyHz: PitchMath.frequency(forMidiNumber: midi), confidence: confidence)
    }

    private func settle(_ model: inout PitchMeterModel, midi: Double, times: Int = 5) -> PitchMeterDisplay {
        var display = PitchMeterDisplay.idle
        for _ in 0..<times { display = model.update(estimate: estimate(midi), rms: 0.1) }
        return display
    }

    @Test func withoutAScoreTheBarMeasuresFromTheNearestNote() {
        var model = PitchMeterModel()
        let display = settle(&model, midi: 69.1)
        #expect(display.state == .tracking)
        #expect(display.heardNoteName == "A4")
        #expect(display.expectedNoteName == nil)
        #expect(display.scaleLimitCents == 50)
        #expect(abs((display.cents ?? 0) - 10) < 0.5)
        #expect(abs(display.level - 0.2) < 0.02)
        #expect(!display.isInTune)
        #expect(settle(&model, midi: 69.02).isInTune)
    }

    @Test func withAScoreTheBarMeasuresFromTheExpectedNote() {
        var model = PitchMeterModel()
        model.expectedSoundingMidi = 69
        let flat = settle(&model, midi: 68.7)
        #expect(flat.expectedNoteName == "A4")
        #expect(flat.scaleLimitCents == 100)
        #expect(abs((flat.cents ?? 0) + 30) < 0.5)
        #expect(abs(flat.level + 0.3) < 0.01)
        #expect(!flat.isPlayingDifferentNote)
        // Past the halfway point she is nearer another note: say so, and the bar keeps going.
        var other = PitchMeterModel()
        other.expectedSoundingMidi = 69
        let different = settle(&other, midi: 70.1)
        #expect(different.isPlayingDifferentNote)
        #expect(different.heardNoteName == "B♭4")
        #expect(!different.isInTune)
        #expect(different.level == 0.1 * 10 / 1 * 1 || different.level > 0.99)
    }

    @Test func aClarinetShowsTheWrittenNameAndTheSoundingOne() {
        var model = PitchMeterModel()
        model.transposition = .bFlatClarinet
        model.expectedSoundingMidi = 69
        let display = settle(&model, midi: 69)
        #expect(display.heardNoteName == "B4")
        #expect(display.soundingNoteName == "A4")
        #expect(display.expectedNoteName == "B4")
    }

    @Test func silenceQuietnessAndUnsteadyAreDistinctStates() {
        var model = PitchMeterModel()
        #expect(model.update(estimate: nil, rms: 0).state == .silent)
        _ = settle(&model, midi: 69)
        #expect(model.update(estimate: nil, rms: 0.01).state == .tooQuiet)
        #expect(model.update(estimate: nil, rms: 0.1).state == .unsteady)
        #expect(model.update(estimate: estimate(69, confidence: 0.2), rms: 0.1).state == .unsteady)
    }

    @Test func theLastReadingIsHeldBrieflyAfterTheSoundStops() {
        var model = PitchMeterModel()
        _ = settle(&model, midi: 69)
        for _ in 0..<PitchMeterModel.holdUpdates {
            #expect(model.update(estimate: nil, rms: 0).state == .tracking)
        }
        #expect(model.update(estimate: nil, rms: 0).state == .silent)
    }

    @Test func aNewNoteStartsTheSmoothingOver() {
        var model = PitchMeterModel()
        _ = settle(&model, midi: 69)
        let next = model.update(estimate: estimate(72), rms: 0.1)
        #expect(next.heardNoteName == "C5")
        // Small jitter around a note is smoothed by the median.
        var steady = PitchMeterModel()
        _ = settle(&steady, midi: 69)
        let jittered = steady.update(estimate: estimate(69.3), rms: 0.1)
        #expect(abs(jittered.cents ?? 99) < 5)
    }

    @Test func resetClearsTheMeterAndCalibrationShiftsIt() {
        var model = PitchMeterModel()
        model.calibrationCents = -20
        let display = settle(&model, midi: 68.8)
        #expect(display.isInTune)
        model.reset()
        #expect(model.update(estimate: nil, rms: 0).state == .silent)
    }

    @Test func wordsAndColorsMatchTheDistance() {
        let sharp = PitchMeterModel.describe(cents: 12)
        let flat = PitchMeterModel.describe(cents: -12)
        let inTune = PitchMeterModel.describe(cents: 2)
        #expect(Set([sharp, flat, inTune]).count == 3)
        #expect(PitchMeterColorTier.tier(forFraction: 0.05) == .onNote)
        #expect(PitchMeterColorTier.tier(forFraction: -0.3) == .close)
        #expect(PitchMeterColorTier.tier(forFraction: 0.5) == .off)
        #expect(PitchMeterColorTier.tier(forFraction: -1) == .far)
    }

    // MARK: Instrument choice and detection

    @Test func aManualChoiceAlwaysOverridesAuto() {
        let detected = InstrumentDetection(kind: .piano, confidence: 0.9)
        #expect(InstrumentChoice.auto.profile(detected: detected) == .piano)
        #expect(InstrumentChoice.auto.profile(detected: nil) == .generic)
        #expect(InstrumentChoice.clarinet.profile(detected: detected) == .bFlatClarinet)
        #expect(InstrumentChoice.other.profile(detected: detected) == .generic)
        #expect(InstrumentChoice.piano.profile(detected: nil) == .piano)
        for choice in InstrumentChoice.allCases { #expect(!choice.displayName.isEmpty) }
    }

    private func detect(audio: [Float], profile: InstrumentProfile) throws -> InstrumentDetection? {
        var analyzer = try #require(AudioAnalyzer(profile: profile, sampleRate: SyntheticAudio.sampleRate))
        var detector = InstrumentDetector()
        var result: InstrumentDetection?
        for frame in analyzer.append(audio) { result = detector.observe(frame) ?? result }
        return result
    }

    @Test func aSingleStrongOddHarmonicLineIsAClarinet() throws {
        let audio = SyntheticAudio.tone(midis: [57], seconds: 3, oddOnly: true)
        let result = try detect(audio: audio, profile: .generic)
        #expect(result?.kind == .bFlatClarinet, "detected: \(String(describing: result))")
    }

    @Test func chordsAreAPiano() throws {
        let audio = SyntheticAudio.tone(midis: [48, 64, 67, 72], seconds: 3)
        #expect(try detect(audio: audio, profile: .generic)?.kind == .piano)
    }

    @Test func tooLittleSoundGivesNoAnswerYet() throws {
        #expect(try detect(audio: SyntheticAudio.tone(midis: [57], seconds: 0.5, oddOnly: true), profile: .generic) == nil)
        #expect(try detect(audio: SyntheticAudio.silence(seconds: 3), profile: .generic) == nil)
    }

    // MARK: Teach the note

    @Test func exercisesListTheirNotes() {
        #expect(TeachingExercise.singleNote(soundingMidi: 60).targets == [60])
        #expect(TeachingExercise.majorScale(tonicSoundingMidi: 60).targets == [60, 62, 64, 65, 67, 69, 71, 72])
        #expect(TeachingExercise.chromatic(fromSoundingMidi: 60, toSoundingMidi: 63).targets == [60, 61, 62, 63])
        #expect(TeachingExercise.chromatic(fromSoundingMidi: 63, toSoundingMidi: 61).targets == [63, 62, 61])
        #expect(TeachingExercise.longTones(soundingMidis: [50, 55]).targets == [50, 55])
    }

    @Test func holdingTheNoteInTuneMovesOnAndLeavingTheZoneStartsOver() {
        var session = TeachTheNoteSession(exercise: .longTones(soundingMidis: [60, 62]), instrument: .bFlatClarinet)
        #expect(session.currentTargetMidi == 60)
        #expect(session.update(centsFromTarget: nil, isDifferentNote: false, time: 0) == .listenThenPlay)
        #expect(session.update(centsFromTarget: 30, isDifferentNote: false, time: 0.1) == .adjust(cents: 30))
        #expect(session.update(centsFromTarget: 2, isDifferentNote: false, time: 0.2) == .holding(progress: 0))
        if case .holding(let progress) = session.update(centsFromTarget: 1, isDifferentNote: false, time: 0.7) {
            #expect(abs(progress - 0.5) < 0.001)
        } else { Issue.record("expected holding") }
        // Drifting out resets the hold.
        #expect(session.update(centsFromTarget: -20, isDifferentNote: false, time: 0.9) == .adjust(cents: -20))
        #expect(session.update(centsFromTarget: 0, isDifferentNote: false, time: 1.0) == .holding(progress: 0))
        #expect(session.update(centsFromTarget: 0, isDifferentNote: false, time: 2.1) == .succeeded)
        #expect(session.currentTargetMidi == 62)
        #expect(session.successes == 1 && abs(session.progress - 0.5) < 0.001)
        #expect(session.update(centsFromTarget: 0, isDifferentNote: false, time: 3) == .holding(progress: 0))
        #expect(session.update(centsFromTarget: 0, isDifferentNote: false, time: 4.2) == .finished)
        #expect(session.isFinished && session.currentTargetMidi == nil)
        #expect(session.update(centsFromTarget: 0, isDifferentNote: false, time: 5) == .finished)
    }

    @Test func aDifferentNoteIsCalledOutAndSkippingMovesOn() {
        var session = TeachTheNoteSession(exercise: .chromatic(fromSoundingMidi: 60, toSoundingMidi: 61), instrument: .piano)
        #expect(session.update(centsFromTarget: 5, isDifferentNote: true, time: 0) == .differentNote)
        session.restartCurrentNote()
        session.skip()
        #expect(session.currentTargetMidi == 61 && session.skipped == 1)
        session.skip()
        #expect(session.isFinished)
        session.skip()
        #expect(session.skipped == 2)
        #expect(TeachTheNoteSession(exercise: .longTones(soundingMidis: []), instrument: .piano).progress == 1)
    }

    @Test func coachingIsSpecificToTheInstrumentAndTheDirection() {
        let clarinet = TeachTheNoteSession(exercise: .singleNote(soundingMidi: 60), instrument: .bFlatClarinet)
        let piano = TeachTheNoteSession(exercise: .singleNote(soundingMidi: 60), instrument: .piano)
        let feedbacks: [TeachingFeedback] = [
            .listenThenPlay, .differentNote, .adjust(cents: 10), .adjust(cents: 40), .adjust(cents: -10), .adjust(cents: -40),
            .holding(progress: 0.5), .succeeded, .finished
        ]
        let clarinetWords = feedbacks.map { clarinet.coaching(for: $0) }
        #expect(clarinetWords.allSatisfy { !$0.isEmpty })
        #expect(Set(clarinetWords).count == feedbacks.count)
        #expect(clarinet.coaching(for: .adjust(cents: 40)) != piano.coaching(for: .adjust(cents: 40)))
        #expect(clarinet.coaching(for: .differentNote) != piano.coaching(for: .differentNote))
    }

    // MARK: FFT tuning and the verifier

    /// A note built from chosen harmonics; `weights` overrides a harmonic's loudness (default 0.2 / number).
    private func partials(
        fundamentalMidi: Double, harmonics: [Int], seconds: Double = 0.4, weights: [Int: Float] = [:]
    ) -> [Float] {
        let fundamental = PitchMath.frequency(forMidiNumber: fundamentalMidi)
        let count = Int(seconds * SyntheticAudio.sampleRate)
        return (0..<count).map { index in
            harmonics.reduce(Float(0)) { total, harmonic in
                let weight = weights[harmonic] ?? 0.2 / Float(harmonic)
                return total + weight * Float(sin(2 * .pi * fundamental * Double(harmonic) * Double(index) / SyntheticAudio.sampleRate))
            }
        }
    }

    @Test func tuningPresetsGrowForPrecision() {
        #expect(AnalysisTuning.tuner.frameSize > AnalysisTuning.playAlong.frameSize)
        #expect(AnalysisTuning.lowPiano.frameSize > AnalysisTuning.tuner.frameSize)
        #expect(AnalysisTuning.forTuner(lowestSoundingMidi: 21) == .lowPiano)
        #expect(AnalysisTuning.forTuner(lowestSoundingMidi: 50) == .tuner)
        #expect(AnalysisTuning.playAlong.hopSize < AnalysisTuning.tuner.hopSize)
    }

    @Test func theSpectrumPeakIsRefinedToAFractionOfABin() throws {
        let analyzer = try #require(SpectrumAnalyzer(frameSize: 8192, sampleRate: 44100))
        let target = PitchMath.frequency(forMidiNumber: 69.3)   // 30 cents above A4
        let spectrum = analyzer.analyze(samples: partials(fundamentalMidi: 69.3, harmonics: [1]))
        let refined = try #require(PitchVerifier.refinedFrequency(near: 440, in: spectrum))
        #expect(abs(PitchMath.cents(from: target, to: refined)) < 4)
    }

    @Test func aWeakFundamentalIsStillFoundByTheHarmonicProduct() throws {
        // Low piano notes can have a weak fundamental with strong overtones.
        let analyzer = try #require(SpectrumAnalyzer(frameSize: 8192, sampleRate: 44100))
        let spectrum = analyzer.analyze(samples: partials(fundamentalMidi: 57, harmonics: [1, 2, 3, 4], weights: [1: 0.04, 2: 0.2, 3: 0.2, 4: 0.15]))
        let found = try #require(PitchVerifier.harmonicProductFrequency(in: spectrum, minimumHz: 100, maximumHz: 1000))
        #expect(abs(PitchMath.cents(from: PitchMath.frequency(forMidiNumber: 57), to: found)) < 15)
        #expect(PitchVerifier.harmonicProductFrequency(in: spectrum, minimumHz: 1000, maximumHz: 100) == nil)
    }

    @Test func octaveMistakesAreCorrectedAndAgreementIsAveraged() throws {
        let analyzer = try #require(SpectrumAnalyzer(frameSize: 8192, sampleRate: 44100))
        let spectrum = analyzer.analyze(samples: partials(fundamentalMidi: 60, harmonics: [1, 2, 3, 4]))
        let truth = PitchMath.frequency(forMidiNumber: 60)
        // A tracker that said an octave too low or too high is overruled by the spectrum.
        for wrong in [truth / 2, truth * 2] {
            let verified = PitchVerifier.verify(PitchEstimate(frequencyHz: wrong, confidence: 0.9), in: spectrum, minimumHz: 100, maximumHz: 1000)
            #expect(abs(PitchMath.cents(from: truth, to: verified.frequencyHz)) < 15)
            #expect(!verified.octaveAgreed)
            #expect(verified.confidence < 0.9)
        }
        // A correct estimate is kept and refined.
        let agreed = PitchVerifier.verify(PitchEstimate(frequencyHz: truth * 1.002, confidence: 0.9), in: spectrum, minimumHz: 100, maximumHz: 1000)
        #expect(agreed.octaveAgreed && agreed.confidence == 0.9)
        #expect(abs(PitchMath.cents(from: truth, to: agreed.frequencyHz)) < 5)
        // An unrelated disagreement is distrusted, not overruled.
        let odd = PitchVerifier.verify(PitchEstimate(frequencyHz: truth * 1.5, confidence: 0.9), in: spectrum, minimumHz: 100, maximumHz: 1000)
        #expect(!odd.octaveAgreed && odd.confidence < 0.5)
    }

    @Test func theTunerSettingReadsALowNoteMoreExactlyThanPlayAlong() throws {
        // A2 (110 Hz), 20 cents sharp.
        let audio = partials(fundamentalMidi: 45.2, harmonics: [1, 2, 3], seconds: 1.0)
        var tuner = try #require(AudioAnalyzer(profile: .piano, sampleRate: 44100, tuning: .tuner))
        let note = try #require(tuner.append(audio).last?.nearestNote)
        #expect(note.midiNumber == 45)
        #expect(abs(note.centsOffset - 20) < 4)
    }
}
