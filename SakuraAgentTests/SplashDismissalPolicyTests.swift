import Testing
import Foundation
@testable import SakuraAgent

struct SplashDismissalPolicyTests {
    private let launchDate = Date(timeIntervalSinceReferenceDate: 1000)

    @Test func remainingDelayIsTheFullDurationRightAtLaunch() {
        let policy = SplashDismissalPolicy(minimumDisplayDuration: 1.2)

        #expect(policy.remainingDelay(launchDate: launchDate, now: launchDate) == 1.2)
    }

    @Test func remainingDelayShrinksAsTimePasses() {
        let policy = SplashDismissalPolicy(minimumDisplayDuration: 1.2)
        let now = launchDate.addingTimeInterval(0.5)

        let remaining = policy.remainingDelay(launchDate: launchDate, now: now)

        #expect(abs(remaining - 0.7) < 0.0001)
    }

    @Test func remainingDelayIsZeroOnceTheMinimumHasElapsed() {
        let policy = SplashDismissalPolicy(minimumDisplayDuration: 1.2)
        let now = launchDate.addingTimeInterval(5)

        #expect(policy.remainingDelay(launchDate: launchDate, now: now) == 0)
    }

    @Test func remainingDelayNeverGoesNegative() {
        let policy = SplashDismissalPolicy(minimumDisplayDuration: 1.2)
        let now = launchDate.addingTimeInterval(1.2)

        #expect(policy.remainingDelay(launchDate: launchDate, now: now) == 0)
    }
}
