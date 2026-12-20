import Foundation

/// A clef: the sign (G, F, C or percussion) and the staff line it sits on.
nonisolated struct MusicClef: Equatable, Sendable {
    let sign: String
    let line: Int

    static let treble = MusicClef(sign: "G", line: 2)
    static let bass = MusicClef(sign: "F", line: 4)
    static let alto = MusicClef(sign: "C", line: 3)
    static let tenor = MusicClef(sign: "C", line: 4)
}

/// Written note shapes, from longest to shortest.
nonisolated enum MusicNoteType: String, Sendable {
    case whole, half, quarter, eighth
    case sixteenth = "16th"
    case thirtySecond = "32nd"
    case sixtyFourth = "64th"
    case breve, long
}

/// A tuplet's ratio: `actualNotes` are played in the time of `normalNotes`
/// (a triplet is 3 in the time of 2).
nonisolated struct MusicTupletRatio: Equatable, Sendable {
    let actualNotes: Int
    let normalNotes: Int
}

/// One note or rest inside a measure. Times are in "divisions", the
/// measure's own subdivision of a quarter note (`MusicMeasure.divisionsPerQuarter`),
/// so a chord is several notes sharing one `startDivision`.
nonisolated struct MusicNote: Equatable, Sendable {
    /// `nil` for a rest.
    let pitch: MusicPitch?
    /// Offset from the start of the measure, in divisions.
    let startDivision: Int
    let durationDivisions: Int
    let voice: Int
    /// 1 = upper staff (right hand), 2 = lower staff (left hand), and so on.
    let staffNumber: Int
    let noteType: MusicNoteType?
    let dotCount: Int
    let isChordMember: Bool
    let isGraceNote: Bool
    let tiesToNext: Bool
    let tiedFromPrevious: Bool
    /// Set when the note belongs to a tuplet (MusicXML `time-modification`).
    var tuplet: MusicTupletRatio?
    /// Slurs that begin on this note (a slur joins notes of different pitch, unlike a tie).
    var slurStartCount = 0
    /// Slurs that end on this note.
    var slurStopCount = 0

    var isRest: Bool { pitch == nil }
}

/// Navigation marks on a measure (MusicXML `<sound>` attributes): the signs
/// and jump instructions behind D.C., D.S., coda and fine.
nonisolated struct MusicNavigationMarks: Equatable, Sendable {
    /// This measure carries a segno sign with this label.
    var segnoLabel: String?
    /// This measure carries the coda sign (the landing spot) with this label.
    var codaLabel: String?
    /// After the jump, play up to here and jump to the coda with this label ("To Coda").
    var toCodaLabel: String?
    /// "D.C.": after this measure, go back to the start.
    var isDaCapo = false
    /// "D.S.": after this measure, go back to the segno with this label.
    var dalSegnoLabel: String?
    /// "Fine": after a D.C./D.S. jump, the piece ends after this measure.
    var isFine = false

    var isEmpty: Bool { self == MusicNavigationMarks() }
}

/// One measure with the attributes in force for it (they carry forward from
/// earlier measures in the file, so each measure is self-contained).
nonisolated struct MusicMeasure: Equatable, Sendable {
    let number: String
    var notes: [MusicNote]
    var divisionsPerQuarter: Int
    var beatsPerMeasure: Int
    var beatUnit: Int
    /// Key signature as a count of sharps (positive) or flats (negative).
    var keyFifths: Int
    /// Clef in force for each staff number.
    var clefsByStaff: [Int: MusicClef]
    var startsRepeat: Bool
    var endsRepeat: Bool
    /// Total times the repeated passage is played (MusicXML default is 2).
    var repeatPlayCount: Int
    /// First/second-ending numbers this measure belongs to; empty when none.
    var endingNumbers: [Int]
    var tempoBeatsPerMinute: Double?
    /// D.C./D.S./coda/fine marks; empty for most measures.
    var navigation = MusicNavigationMarks()

    /// Length of a full measure in divisions, from the time signature.
    var fullMeasureDivisions: Int {
        guard beatUnit > 0 else { return 0 }
        return divisionsPerQuarter * 4 * beatsPerMeasure / beatUnit
    }
}

/// One instrument or hand group (a piano is a single part with two staves).
nonisolated struct MusicPart: Equatable, Sendable {
    let id: String
    var name: String
    var staffCount: Int
    var measures: [MusicMeasure]
}

/// A whole piece, as read from MusicXML, MIDI or a scan. Everything else
/// (rendering, scoring, playback, export) reads this one type.
nonisolated struct MusicScore: Equatable, Sendable {
    var title: String
    var composer: String
    var parts: [MusicPart]
    /// First tempo marking found, if any.
    var initialTempoBeatsPerMinute: Double?

    var measureCount: Int { parts.map(\.measures.count).max() ?? 0 }
}
