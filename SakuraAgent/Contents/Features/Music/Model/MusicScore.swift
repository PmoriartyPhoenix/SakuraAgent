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

/// A decoration on one note.
nonisolated enum MusicOrnament: Equatable, Sendable {
    case trill
    /// The short trill (an upper mordent: main note, the note above, main note).
    case invertedMordent
    /// The mordent with a line through it (main note, the note below, main note).
    case mordent
    case turn
    case fermata
}

/// A mark on the note itself: how it is played, or a pause after it.
nonisolated enum MusicArticulation: Equatable, Sendable {
    case staccato
    case staccatissimo
    case accent
    case tenuto
    /// The "^" marcato (MusicXML `strong-accent`).
    case marcato
    /// A breath mark (comma) after the note, important for wind players.
    case breathMark
    /// A caesura ("railroad tracks"): a full stop in the music.
    case caesura
}

/// How a measure's right barline is drawn.
nonisolated enum MusicBarStyle: Equatable, Sendable {
    case regular
    case double
    /// Thin then thick: the end of the piece or a section.
    case final
}

/// The shape of a notehead; everything but `normal` is for special effects.
nonisolated enum MusicNoteheadShape: Equatable, Sendable {
    case normal
    /// An "x": a muted or percussive note.
    case x
    case diamond
    case triangle
    case slash
}

/// How the time signature is shown.
nonisolated enum MusicTimeSymbol: Equatable, Sendable {
    /// Numbers, such as 3/4.
    case numbers
    /// A "C" for 4/4.
    case common
    /// A "C" with a line for 2/2.
    case cut
}

/// A mark between notes, tied to a staff and a position in the measure.
nonisolated enum MusicDirectionKind: Equatable, Sendable {
    /// A loudness mark such as "p", "mf" or "sfz".
    case dynamic(String)
    case pedalStart
    case pedalChange
    case pedalStop
    /// A hairpin: `true` for a crescendo (opening), `false` for a diminuendo (closing).
    case wedgeStart(isCrescendo: Bool)
    case wedgeStop
    /// An octave bracket such as "8va" or "8vb"; notes under it are written
    /// `octaveOffset` octaves from where they sound.
    case octaveShiftStart(label: String, octaveOffset: Int)
    case octaveShiftStop
    /// Words in the music: "dolce", "rit.", "Allegro".
    case words(String)
    /// A tempo mark such as "♩ = 120".
    case metronome(String)
    /// A rehearsal letter or number.
    case rehearsal(String)
    case segno
    case coda
}

nonisolated struct MusicDirection: Equatable, Sendable {
    /// Offset from the start of the measure, in divisions.
    let startDivision: Int
    let staffNumber: Int
    let kind: MusicDirectionKind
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
    var ornaments: [MusicOrnament] = []
    var articulations: [MusicArticulation] = []
    /// A rolled chord (arpeggio line before the chord).
    var isArpeggiated = false
    /// Slashes through the stem for a single-note tremolo (0 = none).
    var tremoloSlashes = 0
    /// Finger number text, such as "3" or "5-4".
    var fingering: String?
    var glissandoStarts = false
    var glissandoStops = false
    /// A grace note with a slash through the stem (acciaccatura).
    var isSlashedGrace = false
    /// A small "cue" note that shows another instrument's part and is not played.
    var isCue = false
    var notehead = MusicNoteheadShape.normal
    /// Two-note tremolo: this note begins or ends the pair (slashes between them).
    var twoNoteTremoloStarts = false
    var twoNoteTremoloStops = false
    var twoNoteTremoloSlashes = 0
    /// The wavy line that extends a trill over later notes begins or ends here.
    var wavyLineStarts = false
    var wavyLineStops = false
    /// Octaves between where the note sounds and where it is written (an 8va bracket gives -1).
    var writtenOctaveOffset = 0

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
    /// Dynamics, pedal, hairpins and octave brackets, in the order they appear.
    var directions: [MusicDirection] = []
    var endBarStyle = MusicBarStyle.regular
    var timeSymbol = MusicTimeSymbol.numbers
    var keyIsMinor = false
    /// This measure starts a rest that lasts this many measures (`nil` for none).
    var multipleRestCount: Int?
    /// 1 or 2 when the measure is marked "repeat the previous measure" (a % sign); 0 for none.
    var measureRepeatSlashes = 0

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
    /// Semitones from written to sounding pitch (a B♭ clarinet is -2). Zero for concert pitch.
    var transposeSemitones = 0

    /// The pitch that actually sounds for a written pitch.
    func soundingMidiNumber(forWritten pitch: MusicPitch) -> Int {
        pitch.midiNumber + transposeSemitones
    }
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
