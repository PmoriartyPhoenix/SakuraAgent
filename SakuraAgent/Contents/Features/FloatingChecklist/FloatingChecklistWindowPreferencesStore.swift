import Foundation

/// Persists the two floating-window conveniences that aren't covered by
/// `NSPanel`'s own frame-autosave mechanism: an opacity slider and a
/// collapsed-to-a-slim-bar toggle (plan: "opacity slider, collapse to a
/// slim bar"). `UserDefaults`-backed like the other small `*Store` types.
nonisolated struct FloatingChecklistWindowPreferencesStore {
    private static let opacityKey = "SakuraAgent.FloatingChecklistOpacity"
    private static let isCollapsedKey = "SakuraAgent.FloatingChecklistIsCollapsed"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// `1.0` (fully opaque) when nothing has been set yet.
    var opacity: Double {
        defaults.object(forKey: Self.opacityKey) as? Double ?? 1.0
    }

    func setOpacity(_ opacity: Double) {
        defaults.set(opacity.clamped(to: 0.2...1.0), forKey: Self.opacityKey)
    }

    var isCollapsed: Bool {
        defaults.bool(forKey: Self.isCollapsedKey)
    }

    func setIsCollapsed(_ isCollapsed: Bool) {
        defaults.set(isCollapsed, forKey: Self.isCollapsedKey)
    }
}

private extension Double {
    nonisolated func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
