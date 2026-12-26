import SwiftUI

/// A regular tuner. The Training button opens the "Teach the note" lessons.
struct TunerView: View {
    @State private var session: MusicListeningSession
    @State private var referenceTone = ReferenceToneController()
    @State private var calibration = TuningCalibrationStore()
    @State private var isTraining = false
    @State private var trainingNote = 69

    init(source: AudioSampleSource = MicrophoneCapture()) {
        _session = State(initialValue: MusicListeningSession(source: source))
    }

    var body: some View {
        VStack(spacing: 14) {
            Picker(appString("Instrument"), selection: $session.choice) {
                ForEach(InstrumentChoice.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)

            if isTraining { trainingPanel } else { tunerPanel }

            HStack {
                Stepper(appString("A4 = \(Int(session.referenceA4Hz)) Hz"), value: $session.referenceA4Hz, in: TunerModel.allowedReferenceRange, step: 1)
                Spacer()
                Button(isTraining ? appString("Back to tuner") : appString("Training")) { isTraining.toggle() }
            }
            if case .failed = session.status {
                Text(appString("The microphone is not available. Check System Settings > Privacy & Security > Microphone."))
                    .foregroundStyle(.red).font(.callout)
            }
        }
        .padding()
        .frame(minWidth: 380)
        .task { session.start() }
        .onDisappear { session.stop(); referenceTone.stop() }
    }

    private var tunerPanel: some View {
        VStack(spacing: 10) {
            if let reading = session.tunerReading {
                Text(reading.writtenName ?? reading.soundingName).font(.system(size: 64, weight: .semibold, design: .rounded))
                if reading.writtenName != nil {
                    Text(appString("Sounds as \(reading.soundingName)")).foregroundStyle(.secondary)
                }
                Text(PitchMeterModel.describe(cents: reading.centsOffset))
                    .foregroundStyle(reading.state == .inTune ? .green : .orange)
                if let advice = TunerModel.advice(for: reading, instrument: session.activeProfile.kind) {
                    Text(advice).font(.callout).multilineTextAlignment(.center)
                }
            } else {
                Text(appString("Play a note")).font(.title2).foregroundStyle(.secondary)
            }
            if session.activeProfile.kind == .bFlatClarinet {
                Picker(appString("Tune to"), selection: $session.tuningTargetMidi) {
                    Text(appString("Any note")).tag(Int?.none)
                    ForEach(ClarinetTuningTarget.allCases, id: \.self) { Text($0.displayName).tag(Int?.some($0.soundingMidi)) }
                }
            }
            HStack {
                Button(referenceTone.isPlaying ? appString("Stop tone") : appString("Play reference tone")) {
                    referenceTone.toggle(frequencyHz: session.referenceA4Hz)
                }
                if let reading = session.tunerReading {
                    Button(appString("Use as calibration")) {
                        calibration.calibrate(measuredCents: reading.centsOffset + session.calibrationCents)
                        session.calibrationCents = calibration.offsetCents
                    }
                }
                if calibration.isActive {
                    Button(appString("Reset calibration")) { calibration.reset(); session.calibrationCents = 0 }
                }
            }
        }
    }

    private var trainingPanel: some View {
        TeachTheNoteView(session: session, instrument: session.activeProfile.kind, startingMidi: trainingNote)
    }
}

/// Plays a reference tone for the tuner.
@MainActor
@Observable
final class ReferenceToneController {
    private(set) var isPlaying = false
    private let player = ReferenceTonePlayer()

    func toggle(frequencyHz: Double) {
        if isPlaying { stop() } else { player.play(frequencyHz: frequencyHz); isPlaying = true }
    }

    func stop() {
        player.stop()
        isPlaying = false
    }
}

/// The Training view: one note at a time, with plain advice for what to change.
struct TeachTheNoteView: View {
    let session: MusicListeningSession
    let instrument: InstrumentProfile.Kind
    @State private var lesson: TeachTheNoteSession
    @State private var feedback = TeachingFeedback.listenThenPlay
    @State private var tone = ReferenceToneController()
    private let startTime = Date()

    init(session: MusicListeningSession, instrument: InstrumentProfile.Kind, startingMidi: Int) {
        self.session = session
        self.instrument = instrument
        _lesson = State(initialValue: TeachTheNoteSession(exercise: .majorScale(tonicSoundingMidi: startingMidi), instrument: instrument))
    }

    var body: some View {
        VStack(spacing: 10) {
            ProgressView(value: lesson.progress)
            if let target = lesson.currentTargetMidi {
                Text(MusicNoteName.name(midi: session.activeProfile.transposition.writtenMidiNumber(fromSounding: target)))
                    .font(.system(size: 56, weight: .semibold, design: .rounded))
            }
            Text(lesson.coaching(for: feedback)).multilineTextAlignment(.center)
            HStack {
                Button(appString("Hear it")) {
                    if let target = lesson.currentTargetMidi {
                        tone.toggle(frequencyHz: PitchMath.frequency(forMidiNumber: Double(target), referenceA4Hz: session.referenceA4Hz))
                    }
                }
                Button(appString("Skip")) { lesson.skip() }
            }
        }
        .onChange(of: session.tunerReading) { _, reading in
            guard let target = lesson.currentTargetMidi else { return }
            let cents = reading.map { Double($0.soundingMidi - target) * 100 + $0.centsOffset }
            feedback = lesson.update(
                centsFromTarget: cents, isDifferentNote: (cents.map { abs($0) > 50 }) ?? false,
                time: Date().timeIntervalSince(startTime))
        }
        .onDisappear { tone.stop() }
    }
}

#Preview { TunerView(source: MicrophoneCapture()) }
