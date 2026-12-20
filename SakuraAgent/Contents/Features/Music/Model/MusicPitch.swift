import Foundation

/// The seven natural note letters. `semitonesAboveC` is the offset of the
/// natural note from C within an octave, used to compute MIDI numbers.
nonisolated enum MusicPitchStep: String, CaseIterable, Sendable {
    case c = "C", d = "D", e = "E", f = "F", g = "G", a = "A", b = "B"

    var semitonesAboveC: Int {
        switch self {
        case .c: return 0
        case .d: return 2
        case .e: return 4
        case .f: return 5
        case .g: return 7
        case .a: return 9
        case .b: return 11
        }
    }

    /// Position of the letter on the staff, counting C = 0 ... B = 6. Used to
    /// place a note on a line or space regardless of its accidental.
    var diatonicIndex: Int {
        switch self {
        case .c: return 0
        case .d: return 1
        case .e: return 2
        case .f: return 3
        case .g: return 4
        case .a: return 5
        case .b: return 6
        }
    }
}

/// A written pitch: letter, accidental (in semitones, -1 flat / +1 sharp) and
/// octave (scientific pitch notation, middle C is C4). This is the *written*
/// pitch; transposing instruments such as the B♭ clarinet sound a different
/// pitch (see the instrument profiles in the Music plan).
nonisolated struct MusicPitch: Equatable, Hashable, Sendable {
    let step: MusicPitchStep
    /// Semitone alteration: -2 double flat ... +2 double sharp.
    let alter: Int
    let octave: Int

    init(step: MusicPitchStep, alter: Int = 0, octave: Int) {
        self.step = step
        self.alter = alter
        self.octave = octave
    }

    /// MIDI note number (middle C = 60).
    var midiNumber: Int {
        (octave + 1) * 12 + step.semitonesAboveC + alter
    }

    /// Absolute diatonic position (C0 = 0), so staff placement is a subtraction.
    var diatonicPosition: Int {
        octave * 7 + step.diatonicIndex
    }

    /// Human-readable name such as "C♯4" or "B♭3".
    var displayName: String {
        let accidental: String
        switch alter {
        case -2: accidental = "𝄫"
        case -1: accidental = "♭"
        case 1: accidental = "♯"
        case 2: accidental = "𝄪"
        default: accidental = ""
        }
        return "\(step.rawValue)\(accidental)\(octave)"
    }

    /// Builds the spelled pitch for a MIDI number: sharps for the black keys,
    /// or flats when `preferFlats` is set (for flat keys such as B♭ major).
    static func fromMidiNumber(_ midiNumber: Int, preferFlats: Bool = false) -> MusicPitch {
        let octave = Int((Double(midiNumber) / 12).rounded(.down)) - 1
        let semitone = ((midiNumber % 12) + 12) % 12
        let sharpSpelling: [(MusicPitchStep, Int)] = [
            (.c, 0), (.c, 1), (.d, 0), (.d, 1), (.e, 0), (.f, 0),
            (.f, 1), (.g, 0), (.g, 1), (.a, 0), (.a, 1), (.b, 0)
        ]
        let flatSpelling: [(MusicPitchStep, Int)] = [
            (.c, 0), (.d, -1), (.d, 0), (.e, -1), (.e, 0), (.f, 0),
            (.g, -1), (.g, 0), (.a, -1), (.a, 0), (.b, -1), (.b, 0)
        ]
        let (step, alter) = (preferFlats ? flatSpelling : sharpSpelling)[semitone]
        return MusicPitch(step: step, alter: alter, octave: octave)
    }
}
