import Foundation

/// A manually-configured stand-in for a real declared age range, used by
/// `PromptSafetyChecker` while `DeclaredAgeRangeProvider`'s actual system
/// request stays disabled (see that file — it needs an entitlement this
/// project's signing doesn't support). Ordered least-to-most permissive;
/// `.basicSafeBrowsing` is the default, per the author's direction to
/// default conservative until a real age range is available.
nonisolated enum BrowsingLevel: Int, CaseIterable, Sendable, Codable {
    case basicSafeBrowsing = 0
    case standard = 1
    case moreOpen = 2

    var displayName: String {
        switch self {
        case .basicSafeBrowsing: String(localized: "Basic Safe Browsing")
        case .standard: String(localized: "Standard")
        case .moreOpen: String(localized: "More Open")
        }
    }

    /// Fed into `PromptSafetyChecker` in place of a real declared age
    /// range — phrased as a content-safety posture rather than a
    /// specific age, since that's all a manually-picked level can
    /// honestly represent.
    var contentContextDescription: String {
        switch self {
        case .basicSafeBrowsing:
            return "The app is set to its most conservative content safety level — judge as if the audience could be a young child unless clearly otherwise."
        case .standard:
            return "The app is set to a standard content safety level — typical of a general teen/family audience."
        case .moreOpen:
            return "The app is set to a more permissive content safety level — typical of an adult audience, though this is still a tutoring app for students."
        }
    }
}

/// Persists the manually-chosen `BrowsingLevel` — `UserDefaults`-backed,
/// same construction pattern as every other small settings store here.
nonisolated struct BrowsingLevelStore {
    private static let key = "SakuraAgent.BrowsingLevel"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var level: BrowsingLevel {
        guard let stored = defaults.object(forKey: Self.key) as? Int, let level = BrowsingLevel(rawValue: stored) else {
            return .basicSafeBrowsing
        }
        return level
    }

    func setLevel(_ level: BrowsingLevel) {
        defaults.set(level.rawValue, forKey: Self.key)
    }
}
