import Foundation
import AVFoundation

/// One thing to do at a moment while a score plays: start or stop a note.
nonisolated struct PlaybackStep: Equatable, Sendable {
    let seconds: Double
    let midiNumber: Int
    let velocity: Int
    let isNoteOn: Bool
}

/// Works out when each note starts and stops, with the tempo scaled. Pure, so it is testable without sound.
nonisolated enum PlaybackSchedule {
    static func steps(timeline: PlaybackTimeline, tempoScale: Double = 1) -> [PlaybackStep] {
        let scale = max(tempoScale, 0.05)
        var steps: [PlaybackStep] = []
        for event in timeline.events where event.durationQuarters > 0 {
            let start = timeline.seconds(atQuarter: event.startQuarter) / scale
            let end = timeline.seconds(atQuarter: event.endQuarter) / scale
            steps.append(PlaybackStep(seconds: start, midiNumber: event.midiNumber, velocity: event.velocity, isNoteOn: true))
            steps.append(PlaybackStep(seconds: max(end, start + 0.02), midiNumber: event.midiNumber, velocity: 0, isNoteOn: false))
        }
        // A note ending exactly when the same note starts again must stop first.
        return steps.sorted { ($0.seconds, $0.isNoteOn ? 1 : 0, $0.midiNumber) < ($1.seconds, $1.isNoteOn ? 1 : 0, $1.midiNumber) }
    }
}

/// Plays a score through the Mac's built-in instrument sounds, so she hears her own piece.
@MainActor
@Observable
final class ScorePlayer {
    private(set) var isPlaying = false

    private let engine = AVAudioEngine()
    private let sampler = AVAudioUnitSampler()
    private var isPrepared = false
    private var task: Task<Void, Never>?
    /// General MIDI program: 0 is the acoustic grand piano, 71 the clarinet.
    var program: UInt8 = 0

    private static let soundBank = URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls")

    init() {}

    func play(timeline: PlaybackTimeline, tempoScale: Double = 1, onFinish: (() -> Void)? = nil) {
        stop()
        prepare()
        let steps = PlaybackSchedule.steps(timeline: timeline, tempoScale: tempoScale)
        guard !steps.isEmpty else { onFinish?(); return }
        isPlaying = true
        task = Task { [weak self] in
            let clock = ContinuousClock()
            let start = clock.now
            for step in steps {
                if Task.isCancelled { break }
                try? await clock.sleep(until: start.advanced(by: .seconds(step.seconds)))
                if Task.isCancelled { break }
                guard let self else { return }
                if step.isNoteOn {
                    self.sampler.startNote(UInt8(clamping: step.midiNumber), withVelocity: UInt8(clamping: step.velocity), onChannel: 0)
                } else {
                    self.sampler.stopNote(UInt8(clamping: step.midiNumber), onChannel: 0)
                }
            }
            guard let self else { return }
            let wasCancelled = Task.isCancelled
            self.allNotesOff()
            self.isPlaying = false
            if !wasCancelled { onFinish?() }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        allNotesOff()
        isPlaying = false
    }

    private func allNotesOff() {
        guard isPrepared else { return }
        for note in 0..<128 { sampler.stopNote(UInt8(note), onChannel: 0) }
    }

    private func prepare() {
        if !isPrepared {
            engine.attach(sampler)
            engine.connect(sampler, to: engine.mainMixerNode, format: nil)
            isPrepared = true
        }
        try? sampler.loadSoundBankInstrument(at: Self.soundBank, program: program, bankMSB: 0x79, bankLSB: 0)
        if !engine.isRunning {
            engine.prepare()
            try? engine.start()
        }
    }
}
