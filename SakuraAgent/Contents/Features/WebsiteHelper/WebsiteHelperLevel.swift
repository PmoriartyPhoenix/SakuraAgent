import Foundation

/// How much hand-holding the Website Helper gives. The user picks a level; the assistant
/// then adapts within that level's range as the conversation shows how comfortable they are
/// (`WixGuidanceSession` spells out each range).
nonisolated enum WebsiteHelperLevel: String, CaseIterable, Identifiable, Equatable, Sendable, Codable {
    case beginner
    case intermediate
    case advanced

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .beginner: appString("Beginner")
        case .intermediate: appString("Intermediate")
        case .advanced: appString("Advanced")
        }
    }

    /// One line for the menu's tooltip.
    var summary: String {
        switch self {
        case .beginner: appString("Very small, plain steps. Grows to slightly bigger steps as you get comfortable.")
        case .intermediate: appString("Medium steps. Moves a little simpler or a little more technical to match you.")
        case .advanced: appString("For people with technical experience: concise, organized into sections and tasks.")
        }
    }

    var systemImage: String {
        switch self {
        case .beginner: "leaf"
        case .intermediate: "slider.horizontal.3"
        case .advanced: "chevron.left.forwardslash.chevron.right"
        }
    }
}

/// The chosen level, remembered across launches. `UserDefaults`-backed like the other small
/// settings stores; beginner until the user picks something else.
nonisolated struct WebsiteHelperLevelStore {
    private static let key = "SakuraAgent.WebsiteHelperLevel"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var level: WebsiteHelperLevel {
        get { defaults.string(forKey: Self.key).flatMap(WebsiteHelperLevel.init(rawValue:)) ?? .beginner }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.key) }
    }
}
