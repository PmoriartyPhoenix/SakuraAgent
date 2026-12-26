import Foundation

/// What she can practise in the Tuner's Training view.
nonisolated enum TeachingExercise: Equatable, Sendable {
    /// One note, until she can hold it in tune.
    case singleNote(soundingMidi: Int)
    /// A major scale up one octave from the tonic.
    case majorScale(tonicSoundingMidi: Int)
    /// Every semitone from one note to another.
    case chromatic(fromSoundingMidi: Int, toSoundingMidi: Int)
    /// A list of notes, each held long (the notes of the piece she is learning, for example).
    case longTones(soundingMidis: [Int])

    /// The sounding notes in order.
    var targets: [Int] {
        switch self {
        case .singleNote(let midi): return [midi]
        case .majorScale(let tonic): return [0, 2, 4, 5, 7, 9, 11, 12].map { tonic + $0 }
        case .chromatic(let from, let to): return from <= to ? Array(from...to) : Array((to...from).reversed())
        case .longTones(let midis): return midis
        }
    }
}

/// What the learner is told right now. The words come from `TeachTheNoteSession.coaching(for:)`.
nonisolated enum TeachingFeedback: Equatable, Sendable {
    /// No sound yet.
    case listenThenPlay
    /// A different note from the target is sounding.
    case differentNote
    /// The right note, not yet in tune: negative `cents` is flat.
    case adjust(cents: Double)
    /// In tune; `progress` runs 0...1 over the hold time.
    case holding(progress: Double)
    /// Held long enough: on to the next note.
    case succeeded
    case finished
}

/// A step-by-step lesson in finding and holding notes. It never grades her or saves anything: it
/// listens, says in plain words what to change, and moves on once she has held the note in tune.
/// Pure state with time passed in, so it is testable without sound or a clock.
nonisolated struct TeachTheNoteSession: Equatable, Sendable {
    /// How long a note must stay in tune.
    var holdSeconds = 1.0
    var zoneCents = TunerModel.inTuneZoneCents

    let targets: [Int]
    let instrument: InstrumentProfile.Kind
    private(set) var index = 0
    private(set) var successes = 0
    private(set) var skipped = 0
    private var holdStartTime: Double?

    init(exercise: TeachingExercise, instrument: InstrumentProfile.Kind) {
        self.targets = exercise.targets
        self.instrument = instrument
    }

    var isFinished: Bool { index >= targets.count }
    var currentTargetMidi: Int? { isFinished ? nil : targets[index] }
    /// 0...1 through the exercise.
    var progress: Double { targets.isEmpty ? 1 : Double(index) / Double(targets.count) }

    /// Feed the latest reading. `centsFromTarget` is nil when there is no steady pitch; with a pitch,
    /// `isDifferentNote` says she is nearer another note than the target.
    mutating func update(centsFromTarget: Double?, isDifferentNote: Bool, time: Double) -> TeachingFeedback {
        guard !isFinished else { return .finished }
        guard let cents = centsFromTarget else {
            holdStartTime = nil
            return .listenThenPlay
        }
        if isDifferentNote {
            holdStartTime = nil
            return .differentNote
        }
        guard abs(cents) <= zoneCents else {
            holdStartTime = nil
            return .adjust(cents: cents)
        }
        let start = holdStartTime ?? time
        holdStartTime = start
        let held = time - start
        if held >= holdSeconds {
            index += 1
            successes += 1
            holdStartTime = nil
            return isFinished ? .finished : .succeeded
        }
        return .holding(progress: max(0, min(1, held / holdSeconds)))
    }

    mutating func skip() {
        guard !isFinished else { return }
        index += 1
        skipped += 1
        holdStartTime = nil
    }

    /// Starts the current note's hold over (after "Hear it again").
    mutating func restartCurrentNote() { holdStartTime = nil }

    // MARK: Coaching words

    /// Plain-language guidance for the learner, specific to her instrument.
    func coaching(for feedback: TeachingFeedback) -> String {
        switch feedback {
        case .listenThenPlay:
            return appString("Listen to the note, then play it.")
        case .differentNote:
            switch instrument {
            case .piano: return appString("That is a different key. Listen again and find the note by ear.")
            default: return appString("That is a different note. Listen again, then check your fingering and the register key.")
            }
        case .adjust(let cents):
            let isClose = abs(cents) <= 15
            if cents > 0 {
                switch instrument {
                case .bFlatClarinet:
                    return isClose ? appString("Very close, a little sharp. Relax your embouchure slightly and ease the air.")
                        : appString("Sharp. Loosen the embouchure and slow the air; check you are not biting.")
                default: return isClose ? appString("Very close, a little sharp.") : appString("Sharp: aim a little lower.")
                }
            }
            switch instrument {
            case .bFlatClarinet:
                return isClose ? appString("Very close, a little flat. Add a little more air support.")
                    : appString("Flat. Firm up the embouchure and use faster, steadier air; a cold clarinet plays flat.")
            default: return isClose ? appString("Very close, a little flat.") : appString("Flat: aim a little higher.")
            }
        case .holding:
            return appString("Hold it steady.")
        case .succeeded:
            return appString("Got it! On to the next note.")
        case .finished:
            return appString("All done. Nice work!")
        }
    }
}
