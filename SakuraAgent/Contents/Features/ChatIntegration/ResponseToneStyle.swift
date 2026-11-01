import Foundation

/// A voice/tone preference layered on top of a mode's own system prompt —
/// never a replacement for it. Deliberately limited to style, not
/// content: every case's `promptInstruction` describes *how* to sound,
/// never *what* to say, do, or skip, so it can never contradict a mode's
/// own guardrails (e.g. Homework Helper never stating the final answer).
/// `.standard` adds nothing, keeping today's behavior as the default.
nonisolated enum ResponseToneStyle: String, CaseIterable, Identifiable, Equatable, Sendable {
    case standard
    case friendlyEncouraging
    case formalProfessional
    case playfulLighthearted
    case directConcise

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standard: String(localized: "Default")
        case .friendlyEncouraging: String(localized: "Friendly & Encouraging")
        case .formalProfessional: String(localized: "Formal & Professional")
        case .playfulLighthearted: String(localized: "Playful & Lighthearted")
        case .directConcise: String(localized: "Direct & Concise")
        }
    }

    /// `nil` for `.standard` — callers skip adding a section entirely
    /// rather than appending a no-op instruction.
    var promptInstruction: String? {
        switch self {
        case .standard:
            return nil
        case .friendlyEncouraging:
            return "Sound warm, friendly, and encouraging."
        case .formalProfessional:
            return "Sound formal and professional."
        case .playfulLighthearted:
            return "Sound playful and lighthearted, with occasional light humor."
        case .directConcise:
            return "Be direct and concise, with minimal small talk."
        }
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

    func tone(for mode: AssistantMode) -> ResponseToneStyle {
        guard
            let stored = defaults.string(forKey: Self.toneKeyPrefix + mode.rawValue),
            let tone = ResponseToneStyle(rawValue: stored)
        else {
            return .standard
        }
        return tone
    }

    func setTone(_ tone: ResponseToneStyle, for mode: AssistantMode) {
        defaults.set(tone.rawValue, forKey: Self.toneKeyPrefix + mode.rawValue)
    }
}
