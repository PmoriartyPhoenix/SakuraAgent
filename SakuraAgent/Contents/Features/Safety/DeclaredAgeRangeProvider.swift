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

    /// `requestAgeRange` is only reachable via a View's
    /// `@Environment(\.requestAgeRange)`, so the caller (a View) passes
    /// it in rather than this type trying to own it.
    func requestIfNeeded(using requestAgeRange: DeclaredAgeRangeAction) async {
        guard !hasRequested else { return }
        hasRequested = true
        do {
            let response = try await requestAgeRange(ageGates: 18)
            switch response {
            case .sharing(let range):
                ageRangeDescription = Self.describe(range)
            case .declinedSharing:
                ageRangeDescription = nil
            }
        } catch {
            ageRangeDescription = nil
        }
    }

    private static func describe(_ range: AgeRangeService.AgeRange) -> String {
        switch (range.lowerBound, range.upperBound) {
        case let (lower?, upper?):
            return "between \(lower) and \(upper) years old"
        case let (lower?, nil):
            return "\(lower) years old or older"
        case let (nil, upper?):
            return "under \(upper) years old"
        case (nil, nil):
            return "an unspecified age"
        }
    }
}
