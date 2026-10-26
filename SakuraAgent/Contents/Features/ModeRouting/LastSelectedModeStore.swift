import Foundation

/// The mode picker's top-level choice: "Auto" (detect from each draft) or
/// a concrete mode pinned by hand.
nonisolated enum LastModeSelection: Equatable, Sendable {
    case auto
    case specific(AssistantMode)
}

/// Persists the mode picker's last top-level selection across launches —
/// "Auto" or whichever concrete mode was last active — the same
/// UserDefaults-single-value shape as `ManualModelOverrideStore`.
nonisolated struct LastSelectedModeStore {
    private static let key = "SakuraAgent.LastSelectedMode"
    private static let autoSentinel = "auto"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// `nil` means nothing has ever been saved (first launch) — callers
    /// should fall back to a sensible concrete default rather than
    /// treating this the same as an explicit "Auto" choice.
    var lastSelection: LastModeSelection? {
        guard let raw = defaults.string(forKey: Self.key) else { return nil }
        if raw == Self.autoSentinel { return .auto }
        guard let mode = AssistantMode(rawValue: raw) else { return nil }
        return .specific(mode)
    }

    func setLastSelection(_ selection: LastModeSelection) {
        switch selection {
        case .auto:
            defaults.set(Self.autoSentinel, forKey: Self.key)
        case .specific(let mode):
            defaults.set(mode.rawValue, forKey: Self.key)
        }
    }
}
