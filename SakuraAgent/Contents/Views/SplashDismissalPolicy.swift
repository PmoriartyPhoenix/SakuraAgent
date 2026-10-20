import Foundation

/// Decides how much longer the splash screen must stay visible once startup
/// reports ready — never dismisses in under `minimumDisplayDuration` total,
/// even when every check passes instantly (a real report: on an
/// already-configured machine, the splash could resolve inside a single
/// SwiftUI frame and never be seen at all). Timing itself (the actual sleep)
/// is kept out of this type and done by `SplashScreenView`, same pattern as
/// `BilingualTitleFadeViewModel`.
nonisolated struct SplashDismissalPolicy: Sendable {
    let minimumDisplayDuration: TimeInterval

    init(minimumDisplayDuration: TimeInterval = 1.2) {
        self.minimumDisplayDuration = minimumDisplayDuration
    }

    /// How much longer to wait before dismissing, given the splash first
    /// appeared at `launchDate` and it's now `now` — zero once the minimum
    /// has already elapsed, never negative.
    func remainingDelay(launchDate: Date, now: Date) -> TimeInterval {
        max(0, minimumDisplayDuration - now.timeIntervalSince(launchDate))
    }
}
