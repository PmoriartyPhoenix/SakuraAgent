import Testing
import Foundation
@testable import SakuraAgent

struct OllamaServiceHealthCheckerTests {
    @Test func reachableReturnsInstalledModelNames() async {
        let checker = OllamaServiceHealthChecker(
            modelListing: FakeOllamaModelListing(behavior: .succeed(modelNames: ["qwen3:8b", "deepseek-r1:8b"]))
        )

        let status = await checker.checkHealth()

        #expect(status == .reachable(installedModelNames: ["qwen3:8b", "deepseek-r1:8b"]))
    }

    @Test func unreachableWhenTheListingThrows() async {
        let checker = OllamaServiceHealthChecker(modelListing: FakeOllamaModelListing(behavior: .fail))

        let status = await checker.checkHealth()

        #expect(status == .unreachable)
    }
}
