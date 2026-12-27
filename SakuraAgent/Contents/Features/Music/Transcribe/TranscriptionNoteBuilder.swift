import Foundation

/// What was heard in one analysis frame.
nonisolated struct TranscriptionFrame: Sendable {
    /// Centre of the analysis window, in seconds.
    let time: Double
    let pitches: [DetectedPitch]
}

nonisolated struct TranscribedNote: Equatable, Sendable {
    let midiNumber: Int
    let start: Double
    let end: Double
}

/// Joins frame-by-frame pitches into notes: a pitch that keeps sounding is one note, a short dropout is
/// bridged, and a sudden jump in strength starts a new note of the same pitch (a repeated key).
nonisolated struct TranscriptionNoteBuilder: Sendable {
    /// Frames a pitch may vanish for and still be the same note.
    var maximumGapFrames = 2
    /// A pitch this many times stronger than a moment ago is a new strike.
    var restrikeRatio: Float = 1.8
    var minimumDurationSeconds = 0.06
    /// How far a long analysis window sees a note early and late: the window centre is this share of
    /// the window length away from the true start (and end) when the note first (last) shows.
    var edgeCorrectionSeconds = 0.0

    private struct OpenNote {
        var firstTime: Double
        var lastTime: Double
        var lastFrame: Int
        var lastMagnitude: Float
    }

    func notes(from frames: [TranscriptionFrame]) -> [TranscribedNote] {
        var open: [Int: OpenNote] = [:]
        var finished: [TranscribedNote] = []

        func close(_ midi: Int, _ note: OpenNote) {
            let start = note.firstTime + edgeCorrectionSeconds
            let end = note.lastTime - edgeCorrectionSeconds
            guard end - start >= minimumDurationSeconds else { return }
            finished.append(TranscribedNote(midiNumber: midi, start: start, end: end))
        }

        for (index, frame) in frames.enumerated() {
            for pitch in frame.pitches {
                if var note = open[pitch.midiNumber], index - note.lastFrame <= maximumGapFrames + 1 {
                    if pitch.magnitude >= note.lastMagnitude * restrikeRatio {
                        // The same key struck again: the old note ends where the new one begins.
                        let boundary = (note.lastTime + frame.time) / 2
                        note.lastTime = boundary
                        close(pitch.midiNumber, note)
                        open[pitch.midiNumber] = OpenNote(firstTime: boundary, lastTime: frame.time, lastFrame: index, lastMagnitude: pitch.magnitude)
                    } else {
                        note.lastTime = frame.time
                        note.lastFrame = index
                        note.lastMagnitude = pitch.magnitude
                        open[pitch.midiNumber] = note
                    }
                } else {
                    if let stale = open[pitch.midiNumber] { close(pitch.midiNumber, stale) }
                    open[pitch.midiNumber] = OpenNote(firstTime: frame.time, lastTime: frame.time, lastFrame: index, lastMagnitude: pitch.magnitude)
                }
            }
            for (midi, note) in open where index - note.lastFrame > maximumGapFrames {
                close(midi, note)
                open[midi] = nil
            }
        }
        for (midi, note) in open { close(midi, note) }
        return finished.sorted { ($0.start, $0.midiNumber) < ($1.start, $1.midiNumber) }
    }
}
