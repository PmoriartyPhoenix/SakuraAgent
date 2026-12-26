import Foundation

/// A piano cannot be tuned by the player, so the tuner measures how far off it is and this keeps that
/// offset for grading, so a slightly flat piano does not make correct notes look wrong. The same
/// offset works for a clarinet that is steadily a few cents off. Kept for the app session only.
@MainActor
@Observable
final class TuningCalibrationStore {
    /// Offsets beyond this are a different problem (a very out-of-tune instrument), not calibration.
    static let maximumOffsetCents = 50.0

    private(set) var offsetCents = 0.0

    var isActive: Bool { abs(offsetCents) >= 0.5 }

    /// Remembers that the instrument reads `measuredCents` from where it should be.
    func calibrate(measuredCents: Double) {
        offsetCents = min(max(measuredCents, -Self.maximumOffsetCents), Self.maximumOffsetCents)
    }

    func reset() { offsetCents = 0 }
}

/// Where the microphone is being used from, which decides whether to offer tuning first.
nonisolated enum MicrophoneUse: Equatable, Sendable {
    /// She is about to play (Play Along, Learn to Write, the Tuner itself).
    case livePlaying
    /// Transcribing from an audio file never needs tuning.
    case audioFile
}

/// Decides when to show the "Tune your instrument first?" banner: once per app session, the first
/// time the microphone starts for live playing, unless it is turned off in Settings. In memory only, so it
/// comes back each launch.
nonisolated struct TunePromptPolicy: Equatable, Sendable {
    var isEnabledInSettings = true
    private(set) var hasBeenHandledThisSession = false

    init(isEnabledInSettings: Bool = true) {
        self.isEnabledInSettings = isEnabledInSettings
    }

    func shouldShowPrompt(for use: MicrophoneUse) -> Bool {
        isEnabledInSettings && !hasBeenHandledThisSession && use == .livePlaying
    }

    /// Call when she taps Tune now, Skip, or finishes tuning: the prompt will not show again this session.
    mutating func markHandled() { hasBeenHandledThisSession = true }
}
