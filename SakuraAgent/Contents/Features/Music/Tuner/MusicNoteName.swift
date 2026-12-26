import Foundation

/// Names of notes for display ("B♭4"). Flats are used for the black keys except F♯, the way
/// players usually say them (B♭ and E♭ for clarinet, for example).
nonisolated enum MusicNoteName {
    private static let flatSpelling = ["C", "D♭", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]
    private static let sharpSpelling = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

    /// MIDI 60 is "C4" (middle C); 69 is "A4".
    static func name(midi: Int, includeOctave: Bool = true, preferFlats: Bool = true) -> String {
        let pitchClass = ((midi % 12) + 12) % 12
        let letter = (preferFlats ? flatSpelling : sharpSpelling)[pitchClass]
        return includeOctave ? "\(letter)\(Int((Double(midi) / 12).rounded(.down)) - 1)" : letter
    }
}

/// The clarinet's registers, by written note. Useful in teaching: the register key and the
/// air support change from one register to the next.
nonisolated enum ClarinetRegister: String, Equatable, Sendable, CaseIterable {
    case chalumeau
    case throat
    case clarion
    case altissimo

    /// Written E3 to F♯4 is the chalumeau, G4 to B♭4 the throat tones, B4 to C6 the clarion, and above that the altissimo.
    static func register(forWrittenMidi midi: Int) -> ClarinetRegister? {
        switch midi {
        case 52...66: return .chalumeau
        case 67...70: return .throat
        case 71...84: return .clarion
        case 85...96: return .altissimo
        default: return nil
        }
    }

    var displayName: String {
        switch self {
        case .chalumeau: return appString("Chalumeau (low) register")
        case .throat: return appString("Throat tones")
        case .clarion: return appString("Clarion (middle) register")
        case .altissimo: return appString("Altissimo (high) register")
        }
    }

    /// One short hint for playing in this register.
    var tip: String {
        switch self {
        case .chalumeau: return appString("Keep the air steady and warm; the low notes can go flat if you relax.")
        case .throat: return appString("These notes are naturally a little unstable; keep the embouchure firm and the air even.")
        case .clarion: return appString("Press the register key with your left thumb; a note that jumps down an octave and a bit means the key was missed.")
        case .altissimo: return appString("Use faster air and a firm embouchure; these notes need careful fingering.")
        }
    }
}
