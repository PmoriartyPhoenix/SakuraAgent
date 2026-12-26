import Foundation

nonisolated struct InstrumentDetection: Equatable, Sendable {
    let kind: InstrumentProfile.Kind
    /// 0...1; below `InstrumentDetector.minimumConfidence` the result is the generic profile.
    let confidence: Double
}

/// The measurements behind the last answer, for the "why" shown next to Auto.
nonisolated struct InstrumentEvidence: Equatable, Sendable {
    /// Share of frames with strong notes nothing explained (several notes at once).
    let polyphonyFraction: Double
    /// Share of steady pitches outside a clarinet's range.
    let outsideClarinetRangeFraction: Double
    /// Average odd-to-even harmonic ratio on single-note frames; high means clarinet-like.
    let meanOddToEvenRatio: Double
}

/// Guesses piano or clarinet by listening for about two seconds: a piano plays several notes at once
/// and reaches outside a clarinet's range; a clarinet is one steady line with strong odd harmonics.
/// It switches only after the same new answer twice in a row (hysteresis), and below a confidence
/// threshold it says "Other" rather than guess, because grading with the wrong profile is the main risk.
nonisolated struct InstrumentDetector {
    static let minimumConfidence = 0.55
    /// Sound frames to gather before the first answer (about 1.5 s at 86 frames a second).
    var framesBeforeFirstAnswer = 120
    /// Sound frames between later re-checks.
    var framesBetweenChecks = 60
    /// Only the most recent frames count, so a change of instrument is noticed.
    var maximumFramesKept = 240

    private struct Observation {
        let hasExtraNotes: Bool
        let pitchedMidi: Int?
        let oddToEven: Float?
    }

    private var observations: [Observation] = []
    private var framesSinceLastCheck = 0
    private(set) var current: InstrumentDetection?
    private(set) var lastEvidence: InstrumentEvidence?
    private var pendingKind: InstrumentProfile.Kind?

    init() {}

    mutating func reset() {
        observations.removeAll()
        framesSinceLastCheck = 0
        current = nil
        pendingKind = nil
    }

    /// Feed every analysis frame; returns the current answer once there is one.
    mutating func observe(_ frame: AnalysisFrame) -> InstrumentDetection? {
        guard frame.rms >= 0.01 else { return current }
        let midi = frame.nearestNote?.midiNumber
        let extras = ExpectedNoteDetector().unexpectedNotes(expected: midi.map { [$0] } ?? [], in: frame.spectrum, maximumCount: 3)
        // Without a steady pitch the one note sounding would itself look "extra", so it takes two to count.
        let hasExtraNotes = midi == nil ? extras.count >= 2 : !extras.isEmpty
        let oddToEven = frame.pitch.map { frame.spectrum.oddToEvenRatio(fundamentalHz: $0.frequencyHz) }
        observations.append(Observation(hasExtraNotes: hasExtraNotes, pitchedMidi: midi, oddToEven: oddToEven))
        if observations.count > maximumFramesKept { observations.removeFirst(observations.count - maximumFramesKept) }
        framesSinceLastCheck += 1

        let needed = current == nil && pendingKind == nil ? framesBeforeFirstAnswer : framesBetweenChecks
        guard observations.count >= framesBeforeFirstAnswer, framesSinceLastCheck >= needed else { return current }
        framesSinceLastCheck = 0
        let candidate = evaluate()
        guard let held = current else {
            // The first answer is taken as soon as it is clear.
            current = candidate
            return current
        }
        if candidate.kind == held.kind {
            pendingKind = nil
            current = candidate
        } else if pendingKind == candidate.kind {
            // Same new answer twice: switch.
            pendingKind = nil
            current = candidate
        } else {
            pendingKind = candidate.kind
        }
        return current
    }

    private mutating func evaluate() -> InstrumentDetection {
        let total = Double(observations.count)
        let pitched = observations.compactMap(\.pitchedMidi)
        let extraFraction = Double(observations.filter(\.hasExtraNotes).count) / total
        let outsideClarinet = pitched.filter { !InstrumentProfile.bFlatClarinet.containsSounding(midi: $0) }.count
        let outsideFraction = pitched.isEmpty ? 0 : Double(outsideClarinet) / Double(pitched.count)
        let ratios = observations.filter { !$0.hasExtraNotes }.compactMap(\.oddToEven)
        let meanOddToEven = ratios.isEmpty ? 1 : Double(ratios.reduce(0, +)) / Double(ratios.count)
        lastEvidence = InstrumentEvidence(
            polyphonyFraction: extraFraction, outsideClarinetRangeFraction: outsideFraction, meanOddToEvenRatio: meanOddToEven
        )

        // Evidence for the piano: several notes at once, or notes beyond the clarinet's reach.
        let pianoScore = min(1, extraFraction * 2.5 + outsideFraction * 2)
        // Evidence for the clarinet: one steady line (few extras) with a strongly odd harmonic mix.
        let clarinetScore = min(1, max(0, (meanOddToEven - 2) / 4)) * (1 - min(1, extraFraction * 3))
        if pianoScore >= Self.minimumConfidence, pianoScore > clarinetScore {
            return InstrumentDetection(kind: .piano, confidence: pianoScore)
        }
        if clarinetScore >= Self.minimumConfidence {
            return InstrumentDetection(kind: .bFlatClarinet, confidence: clarinetScore)
        }
        return InstrumentDetection(kind: .generic, confidence: 1 - max(pianoScore, clarinetScore))
    }
}

/// The instrument picker's choices. Auto is the default and a manual choice always overrides.
nonisolated enum InstrumentChoice: String, CaseIterable, Equatable, Sendable {
    case auto
    case piano
    case clarinet
    case other

    /// The profile to use now; `detected` only matters for Auto.
    func profile(detected: InstrumentDetection?) -> InstrumentProfile {
        switch self {
        case .auto: return detected.map { InstrumentProfile.profile(for: $0.kind) } ?? .generic
        case .piano: return .piano
        case .clarinet: return .bFlatClarinet
        case .other: return .generic
        }
    }

    var displayName: String {
        switch self {
        case .auto: return appString("Auto")
        case .piano: return appString("Piano")
        case .clarinet: return appString("Clarinet (B♭)")
        case .other: return appString("Other")
        }
    }
}
