import Foundation

/// Which staff to practise: both hands, or one staff first.
nonisolated enum PlayAlongStaffChoice: Hashable, Sendable {
    case all
    case staff(Int)
}

/// The practice settings for a run, set before she presses Listen.
nonisolated struct PlayAlongSettings: Equatable, Sendable {
    /// 0.5...1.0 in the app; 1 is the written tempo.
    var tempoScale = 1.0 {
        didSet { tempoScale = min(max(tempoScale, 0.25), 2) }
    }
    var staff = PlayAlongStaffChoice.all
    /// Quiet seconds before the first note, so she can get ready.
    var countInSeconds = 2.0
    /// Practise only these measures (indices into the written score); nil plays the whole piece.
    var loopMeasures: ClosedRange<Int>?
    /// The cursor waits for the right note instead of moving with the tempo.
    var waitForMe = false

    init() {}
}

/// The notes of one run: what the score expects, when, in seconds from the moment Listen is pressed.
nonisolated struct PlayAlongPlan: Sendable {
    let notes: [ExpectedPlayNote]
    /// Seconds from Listen to the end of the last note.
    let durationSeconds: Double
    let settings: PlayAlongSettings
    private let timeline: PlaybackTimeline
    private let baseSeconds: Double

    /// Builds the plan from a score's playback timeline. Ornament notes (a trill's extra notes) are
    /// not expected, since playing them all is not what the page asks for.
    init(timeline: PlaybackTimeline, settings: PlayAlongSettings) {
        self.settings = settings
        self.timeline = timeline
        var events = timeline.events.filter { !$0.isDecoration }
        if case .staff(let number) = settings.staff { events = events.filter { $0.staffNumber == number } }
        events.sort { ($0.startQuarter, $0.midiNumber) < ($1.startQuarter, $1.midiNumber) }
        if let loop = settings.loopMeasures { events = Self.firstPass(of: events, in: loop) }

        let baseSeconds = events.first.map { timeline.seconds(atQuarter: $0.startQuarter) } ?? 0
        self.baseSeconds = baseSeconds
        let chordStarts = Array(Set(events.map { Int(($0.startQuarter * 1000).rounded()) })).sorted()
        let scale = max(settings.tempoScale, 0.01)
        notes = events.map { event in
            let key = Int((event.startQuarter * 1000).rounded())
            let seconds = (timeline.seconds(atQuarter: event.startQuarter) - baseSeconds) / scale + settings.countInSeconds
            return ExpectedPlayNote(
                chordID: chordStarts.firstIndex(of: key) ?? 0, sourceNoteID: event.sourceNoteID,
                measureIndex: event.sourceNoteID?.measureIndex ?? 0, midi: event.midiNumber, time: seconds
            )
        }
        let lastEnd = events.map(\.endQuarter).max() ?? 0
        durationSeconds = events.isEmpty ? 0 : (timeline.seconds(atQuarter: lastEnd) - baseSeconds) / scale + settings.countInSeconds
    }

    /// The first run of events that stay inside the measure range (a repeat would otherwise bring them back).
    private static func firstPass(of events: [PlaybackEvent], in range: ClosedRange<Int>) -> [PlaybackEvent] {
        func inRange(_ event: PlaybackEvent) -> Bool { event.sourceNoteID.map { range.contains($0.measureIndex) } ?? false }
        guard let first = events.firstIndex(where: inRange) else { return [] }
        return Array(events[first...].prefix { inRange($0) })
    }

    /// Where the cursor line goes `elapsed` seconds after Listen: the measure and how far into it.
    func cursor(atElapsed elapsed: Double) -> ScoreCursor? {
        guard !timeline.measureStarts.isEmpty else { return nil }
        let target = max(0, elapsed - settings.countInSeconds) * max(settings.tempoScale, 0.01) + baseSeconds
        // Time grows with the quarter, so bisect for the quarter that lands on the target.
        var low = 0.0
        var high = max(timeline.totalQuarters, 1)
        for _ in 0..<40 {
            let middle = (low + high) / 2
            if timeline.seconds(atQuarter: middle) < target { low = middle } else { high = middle }
        }
        let quarter = (low + high) / 2
        guard let start = timeline.measureStarts.last(where: { $0.startQuarter <= quarter + 1e-9 }) ?? timeline.measureStarts.first else { return nil }
        return ScoreCursor(measureIndex: start.measureIndex, quarterOffset: max(0, quarter - start.startQuarter))
    }

    /// Seconds (from Listen) at which a count-in click sounds: one per beat, ending on the first note.
    var countInClickTimes: [Double] {
        guard settings.countInSeconds > 0, !settings.waitForMe else { return [] }
        let firstQuarter = notes.isEmpty ? 0 : timeline.events.filter { !$0.isDecoration }.map(\.startQuarter).min() ?? 0
        let beat = 60 / (timeline.beatsPerMinute(atQuarter: firstQuarter) * max(settings.tempoScale, 0.01))
        guard beat > 0.05 else { return [] }
        var times: [Double] = []
        var time = settings.countInSeconds - beat
        while time >= -1e-9 { times.append(max(0, time)); time -= beat }
        return times.reversed()
    }

    /// The notes expected at or after a time, for the cursor and the Pitch Meter.
    func nextNotes(atOrAfter seconds: Double) -> [ExpectedPlayNote] {
        guard let time = notes.first(where: { $0.time >= seconds - 1e-9 })?.time else { return [] }
        return notes.filter { abs($0.time - time) < 1e-9 }
    }
}

/// The "wait for me" cursor: it stays on a chord until every note of it is played (or skipped), then moves on.
nonisolated struct WaitForMeCursor: Equatable, Sendable {
    private let chords: [[ExpectedPlayNote]]
    private(set) var chordIndex = 0
    private var remaining: Set<Int>
    /// Chords she played all of (a skipped chord is not in here).
    private(set) var completedChordIDs = Set<Int>()

    init(plan: PlayAlongPlan) {
        let grouped = Dictionary(grouping: plan.notes, by: \.chordID).values.sorted { ($0.first?.time ?? 0) < ($1.first?.time ?? 0) }
        chords = grouped
        remaining = Set(grouped.first?.map(\.midi) ?? [])
    }

    var isFinished: Bool { chordIndex >= chords.count }
    var currentChord: [ExpectedPlayNote] { isFinished ? [] : chords[chordIndex] }

    /// Reports a note heard; the cursor moves on when the whole chord has been played. Returns true if it moved.
    @discardableResult
    mutating func hear(midi: Int) -> Bool {
        guard !isFinished else { return false }
        remaining.remove(midi)
        guard remaining.isEmpty else { return false }
        completedChordIDs.insert(chords[chordIndex][0].chordID)
        skip()
        return true
    }

    mutating func skip() {
        guard !isFinished else { return }
        chordIndex += 1
        remaining = Set(isFinished ? [] : chords[chordIndex].map(\.midi))
    }
}
