import Foundation

/// Unified identity for "any mode this app can run in" — one of the 3
/// fixed built-in modes, or a user-added custom mode. Used wherever
/// built-in and custom modes need to be referred to uniformly: the mode
/// picker's selection, a custom mode's `parent`, `ChatRuntimeCoordinator`'s
/// routing state.
nonisolated enum ModeReference: Equatable, Hashable, Sendable, Codable {
    case builtIn(AssistantMode)
    case custom(UUID)

    /// A stable string key for `UserDefaults`-backed stores that key by
    /// mode (e.g. `ResponseToneSettingsStore`) — built-ins use their
    /// existing `rawValue` so this introduces no migration for data
    /// already stored under that key.
    var storageKey: String {
        switch self {
        case .builtIn(let mode): mode.rawValue
        case .custom(let id): "custom.\(id.uuidString)"
        }
    }
}
