import Foundation

/// A voice/tone preference layered on top of a mode's own system prompt —
/// never a replacement for it. Deliberately limited to style, not
/// content: every case's `promptInstruction` describes *how* to sound,
/// never *what* to say, do, or skip, so it can never contradict a mode's
/// own guardrails (e.g. Homework Helper never stating the final answer).
/// `.friendlyEncouraging` is the default: it is what every mode uses until a
/// different tone is picked, and the picker always names the tone in use.
nonisolated enum ResponseToneStyle: String, CaseIterable, Identifiable, Equatable, Sendable, Codable {
    case friendlyEncouraging
    case formalProfessional
    case playfulLighthearted
    case directConcise

    /// The tone used when none has been chosen.
    static let defaultTone: ResponseToneStyle = .friendlyEncouraging

    var id: String { rawValue }

    /// Reads a saved tone; anything unrecognised (including the old "standard"
    /// value from before there was a default tone) becomes the default tone.
    init(from decoder: Decoder) throws {
        let storedValue = try decoder.singleValueContainer().decode(String.self)
        self = ResponseToneStyle(rawValue: storedValue) ?? .defaultTone
    }

    var displayName: String {
        switch self {
        case .friendlyEncouraging: appString("Friendly & Encouraging")
        case .formalProfessional: appString("Formal & Professional")
        case .playfulLighthearted: appString("Playful & Lighthearted")
        case .directConcise: appString("Direct & Concise")
        }
    }

    var promptInstruction: String {
        switch self {
        case .friendlyEncouraging:
            return "Sound warm, friendly, and encouraging."
        case .formalProfessional:
            return "Sound formal and professional."
        case .playfulLighthearted:
            return "Sound playful and lighthearted, with occasional light humor."
        case .directConcise:
            return "Keep sentences short and skip small talk — this is about phrasing length only, never about shortening or skipping any teaching steps a mode walks through."
        }
    }

    /// Whether `self` may be selected for `mode` at all — structural, not
    /// just a stronger prompt instruction. `.directConcise` reads too
    /// close to "just give me the answer" for any mode whose guardrail is
    /// to teach toward an answer rather than state it (today, only
    /// Homework Helper), so it's excluded from that mode's choices
    /// entirely rather than trusting the model to keep resisting that
    /// reading under pressure from someone who wants the answer, not the
    /// lesson. If a future mode gets the same "teach, don't just answer"
    /// guardrail, add it to the `guard` below too.
    func isAllowed(for mode: AssistantMode) -> Bool {
        isAllowed(isHomeworkDerived: mode == .homeworkHelper)
    }

    /// Same restriction, generalized for a custom mode: `isHomeworkDerived`
    /// is `true` for Homework Helper itself and for anything copied down
    /// from it through `composeMode` — so wrapping Homework Helper in a
    /// custom mode (even several levels deep) can never re-open the
    /// "Direct & Concise" loophole `isAllowed(for:)` closes for the
    /// built-in mode directly.
    func isAllowed(isHomeworkDerived: Bool) -> Bool {
        guard isHomeworkDerived else { return true }
        return self != .directConcise
    }
}

/// Persists a `ResponseToneStyle` per `AssistantMode` — `UserDefaults`-backed,
/// mirroring `WebSearchSettingsStore`'s per-mode key pattern. Deliberately
/// per-mode rather than one global setting: a tone picked for General
/// Helper shouldn't silently carry over into Homework Helper, where the
/// person configuring it may not want it to read as license to go easier
/// on that mode's own guardrails — even though the instruction text
/// itself never actually does that.
nonisolated struct ResponseToneSettingsStore {
    private static let toneKeyPrefix = "SakuraAgent.ResponseTone."

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Falls back to the default tone both when nothing's stored and when
    /// what's stored isn't allowed for `mode` — e.g. if `.directConcise`
    /// was picked while `mode` was something else and the setting was
    /// never re-saved after switching modes, or `ResponseToneStyle.isAllowed`
    /// grows a new restriction later. Never trusts a persisted value
    /// without re-checking it against the mode asking for it right now.
    func tone(for mode: AssistantMode) -> ResponseToneStyle {
        guard
            let stored = defaults.string(forKey: Self.toneKeyPrefix + mode.rawValue),
            let tone = ResponseToneStyle(rawValue: stored),
            tone.isAllowed(for: mode)
        else {
            return .defaultTone
        }
        return tone
    }

    func setTone(_ tone: ResponseToneStyle, for mode: AssistantMode) {
        defaults.set(tone.rawValue, forKey: Self.toneKeyPrefix + mode.rawValue)
    }
}
