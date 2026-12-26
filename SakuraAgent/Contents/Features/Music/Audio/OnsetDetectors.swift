import Foundation

/// The moment a new note starts.
nonisolated struct Onset: Equatable, Sendable {
    let time: Double
    let strength: Float
}

/// Onsets from a rise in spectral energy ("spectral flux"), for instruments with a clear attack
/// such as the piano. The threshold adapts to the recent loudness, so a soft passage still counts.
nonisolated struct SpectralFluxOnsetDetector {
    var minimumGapSeconds = 0.05
    /// A flux must be this many times the recent median to count.
    var medianMultiplier: Float = 2.5
    /// And at least this large, so silence and hiss never produce onsets.
    var absoluteMinimumFlux: Float = 3
    var historyLength = 24
    /// Magnitudes below this are treated as silence, so leakage around a note in very clean sound
    /// (or a fading note's tail) does not add up to a false onset.
    var noiseGate: Float = 0.5
    /// After an onset, the flux must fall below this share of the threshold before another can start.
    var rearmFraction: Float = 0.4

    private var previousMagnitudes: [Float]?
    private var fluxHistory: [Float] = []
    private var isArmed = true
    private var lastOnsetTime = -Double.infinity

    init() {}

    /// Each bin replaced by the largest magnitude within `radius` bins of it.
    static func nearbyMaximum(of magnitudes: [Float], radius: Int) -> [Float] {
        var result = magnitudes
        for bin in magnitudes.indices {
            let low = max(0, bin - radius)
            let high = min(magnitudes.count - 1, bin + radius)
            var largest = magnitudes[bin]
            for neighbour in low...high where magnitudes[neighbour] > largest { largest = magnitudes[neighbour] }
            result[bin] = largest
        }
        return result
    }

    /// Feed one spectrum per hop, in order.
    mutating func process(spectrum: Spectrum, time: Double) -> Onset? {
        // The previous frame is compared at its loudest nearby bin (within 2 bins), so a note whose
        // peak merely widens as it fades, or drifts slightly, is not mistaken for new sound.
        defer { previousMagnitudes = Self.nearbyMaximum(of: spectrum.magnitudes, radius: 2) }
        guard let previous = previousMagnitudes, previous.count == spectrum.magnitudes.count else { return nil }

        // Log-compressed positive change: loud notes do not drown out soft ones.
        let gate = noiseGate
        func compressed(_ magnitude: Float) -> Float { log1p(max(magnitude - gate, 0) * 2) }
        var flux: Float = 0
        for bin in 1..<spectrum.magnitudes.count {
            let rise = compressed(spectrum.magnitudes[bin]) - compressed(previous[bin])
            if rise > 0 { flux += rise }
        }

        let median = fluxHistory.isEmpty ? 0 : fluxHistory.sorted()[fluxHistory.count / 2]
        let threshold = max(median * medianMultiplier, absoluteMinimumFlux)
        fluxHistory.append(flux)
        if fluxHistory.count > historyLength { fluxHistory.removeFirst() }

        // Once the flux has settled well below the threshold, the detector is ready for the next note.
        if flux < threshold * rearmFraction { isArmed = true }
        // Only a rise that crosses the threshold counts, and not within the minimum gap of the last onset.
        guard flux > threshold, isArmed, time - lastOnsetTime >= minimumGapSeconds else { return nil }
        isArmed = false
        lastOnsetTime = time
        return Onset(time: time, strength: flux)
    }
}

/// Onsets for legato, wind-like playing: a new note starts when the pitch changes (held for two
/// frames in a row to ignore vibrato and glitches), or when the sound dips and swells again on the same pitch.
nonisolated struct PitchChangeOnsetDetector {
    var minimumGapSeconds = 0.06
    /// The level must rise by this factor from its dip to count as a re-tongued note.
    var reattackRatio: Float = 1.8
    var silenceRMS: Float = 0.005

    private var currentMidi: Int?
    private var candidateMidi: Int?
    private var candidateStartTime = 0.0
    private var candidateFrames = 0
    private var dipRMS: Float = 0
    private var isArmedForReattack = false
    private var peakRMS: Float = 0
    private var previousRMS: Float = 0
    private var lastOnsetTime = -Double.infinity

    init() {}

    /// `midi` is the rounded sounding note for this frame, or nil when no steady pitch was found.
    mutating func process(midi: Int?, rms: Float, time: Double) -> Onset? {
        defer { previousRMS = rms }
        let gapOK = time - lastOnsetTime >= minimumGapSeconds

        // Silence ends the current note so the next sound is a new onset.
        if rms < silenceRMS || midi == nil {
            if rms < silenceRMS { currentMidi = nil; candidateMidi = nil; candidateFrames = 0 }
            return nil
        }

        if midi != currentMidi {
            if midi == candidateMidi {
                candidateFrames += 1
            } else {
                candidateMidi = midi
                candidateStartTime = time
                candidateFrames = 1
            }
            // Three frames in a row: the frames while one note changes into the next can briefly
            // read as some other pitch, and those must not count as a note.
            if candidateFrames >= 3, gapOK {
                currentMidi = midi
                candidateMidi = nil
                lastOnsetTime = candidateStartTime
                dipRMS = rms
                peakRMS = rms
                isArmedForReattack = false
                return Onset(time: candidateStartTime, strength: rms)
            }
            return nil
        }

        // Same pitch: look for the dip and swell of a re-tongued note.
        candidateMidi = nil
        peakRMS = max(peakRMS, rms)
        // A swell only counts after the sound has really dipped; otherwise one rising note would
        // trigger again and again as it grows.
        if !isArmedForReattack {
            if rms < peakRMS * 0.6 {
                isArmedForReattack = true
                dipRMS = rms
            }
            return nil
        }
        dipRMS = min(dipRMS, rms)
        if gapOK, rms > dipRMS * reattackRatio, rms > previousRMS {
            lastOnsetTime = time
            dipRMS = rms
            peakRMS = rms
            isArmedForReattack = false
            return Onset(time: time, strength: rms)
        }
        return nil
    }
}
