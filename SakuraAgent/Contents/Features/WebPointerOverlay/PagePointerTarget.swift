import Foundation

/// One arrow+label the overlay should show, described in terms the model
/// can produce without knowing anything about accessibility internals —
/// `SafariOverlayDriving` is responsible for turning `elementDescription`
/// into an actual on-screen point.
nonisolated struct PagePointerTarget: Equatable, Sendable, Identifiable {
    let id = UUID()
    /// What to look for on the page (e.g. "the Publish button", "the email
    /// field") — matched against each candidate element's accessible
    /// title/description/value.
    let elementDescription: String
    /// What to say in the callout bubble next to the arrow.
    let label: String
}

/// A navigation the model requested that isn't to a page already open on
/// the same site, waiting on the user's explicit accept/deny.
nonisolated struct PendingSafariNavigation: Equatable, Sendable, Identifiable {
    let id = UUID()
    let url: URL
    let reason: String
}
