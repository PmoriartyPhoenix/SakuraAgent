import Foundation
import DeclaredAgeRange
import Observation

/// Requests the person's declared age range exactly once per launch via
/// the system's own permission sheet (the Declared Age Range API — see
/// Apple's "Requesting people's age range information in your app"),
/// caches the result, and exposes it as a short, prompt-ready phrase for
/// `PromptSafetyChecker`. The system itself caches responses across
/// launches, so repeat requests are cheap and never re-prompt unless the
/// person's age crosses into a new range.
///
/// `AgeRangeService.isEligibleForAgeFeatures` always returns `false` on
/// macOS (age assurance isn't a legal requirement here), but
/// `requestAgeRange` can still be called directly to get a declared range
/// when one is available — this provider does that unconditionally
/// rather than gating on eligibility, per Apple's own macOS guidance.
@MainActor
@Observable
final class DeclaredAgeRangeProvider {
    private(set) var ageRangeDescription: String?
    private(set) var hasRequested = false
    private let browsingLevelStore = BrowsingLevelStore()

    /// What `PromptSafetyChecker` should actually be told about the
    /// audience: the real declared age range when one is available, else
    /// the manually-configured `BrowsingLevel` (see `BrowsingLevelStore`)
    /// as a stand-in, defaulting to the most conservative level. Never
    /// `nil` — there's always *something* to judge against, even while
    /// the real API stays disabled. Settings' browsing-level slider
    /// greys itself out exactly when `ageRangeDescription` is non-nil,
    /// since a real declared range always takes priority over the manual
    /// stand-in the moment one becomes available.
    var effectiveContentContext: String {
        ageRangeDescription ?? browsingLevelStore.level.contentContextDescription
    }

    /// `requestAgeRange` is only reachable via a View's
    /// `@Environment(\.requestAgeRange)`, so the caller (a View) passes
    /// it in rather than this type trying to own it.
    ///
    /// **Disabled.** The `com.apple.developer.declared-age-range`
    /// entitlement this call needs requires development code signing
    /// with a Team ID, which this project doesn't have (no Apple
    /// Developer account) — the entitlement was removed from
    /// `SakuraAgent.entitlements` to keep the project buildable, and the
    /// actual call below is commented out to match rather than left
    /// calling an API with no entitlement to back it. `ageRangeDescription`
    /// stays `nil`, which `PromptSafetyChecker` already treats as "judge
    /// conservatively" rather than skipping the age dimension — nothing
    /// else depends on this resolving to a real value. To re-enable:
    /// restore the entitlement, configure signing in Xcode, uncomment
    /// the body below, and uncomment `describe(_:)`.
    func requestIfNeeded(using requestAgeRange: DeclaredAgeRangeAction) async {
        guard !hasRequested else { return }
        hasRequested = true
        ageRangeDescription = nil
        // do {
        //     let response = try await requestAgeRange(ageGates: 18)
        //     switch response {
        //     case .sharing(let range):
        //         ageRangeDescription = Self.describe(range)
        //     case .declinedSharing:
        //         ageRangeDescription = nil
        //     @unknown default:
        //         ageRangeDescription = nil
        //     }
        // } catch {
        //     ageRangeDescription = nil
        // }
    }

    // private static func describe(_ range: AgeRangeService.AgeRange) -> String {
    //     switch (range.lowerBound, range.upperBound) {
    //     case let (lower?, upper?):
    //         return "between \(lower) and \(upper) years old"
    //     case let (lower?, nil):
    //         return "\(lower) years old or older"
    //     case let (nil, upper?):
    //         return "under \(upper) years old"
    //     case (nil, nil):
    //         return "an unspecified age"
    //     }
    // }
}
