import Foundation

/// Where the Website Helper / General Helper page-pointer overlay
/// currently stands.
nonisolated enum WebPointerOverlayState: Equatable, Sendable {
    /// Not showing, and nothing has been requested — the default and only
    /// state the app is ever in without explicit user action.
    case inactive
    /// The user activated it, but Accessibility isn't granted yet — the
    /// in-app permission prompt is shown in this state, instead of the
    /// overlay.
    case needsAccessibilityPermission
    /// Showing, with Accessibility already granted.
    case active
}
