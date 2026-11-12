import Testing
@testable import SakuraAgent

struct CategoryResolutionPolicyTests {
    private let policy = CategoryResolutionPolicy()

    @Test func explicitUnblockedRequestWinsOutright() {
        let resolved = policy.resolve(requestedCategory: "news", hinted: ["general"], blocked: [])
        #expect(resolved == ["news"])
    }

    @Test func noRequestFallsBackToTheHint() {
        let resolved = policy.resolve(requestedCategory: nil, hinted: ["science", "it"], blocked: [])
        #expect(resolved == ["science", "it"])
    }

    @Test func blockedRequestFallsBackToTheHintInsteadOfBeingHonored() {
        let resolved = policy.resolve(requestedCategory: "news", hinted: ["science"], blocked: ["news"])
        #expect(resolved == ["science"])
    }

    @Test func blockAlwaysWinsEvenWhenAlsoHinted() {
        let resolved = policy.resolve(requestedCategory: nil, hinted: ["news", "science"], blocked: ["news"])
        #expect(resolved == ["science"])
    }

    @Test func blockedRequestWithNoUsableHintResolvesToEmpty() {
        let resolved = policy.resolve(requestedCategory: "news", hinted: ["news"], blocked: ["news"])
        #expect(resolved.isEmpty)
    }

    @Test func emptyRequestStringIsTreatedAsNoRequest() {
        let resolved = policy.resolve(requestedCategory: "   ", hinted: ["general"], blocked: [])
        #expect(resolved == ["general"])
    }

    @Test func noHintAndNoRequestResolvesToEmpty() {
        let resolved = policy.resolve(requestedCategory: nil, hinted: [], blocked: [])
        #expect(resolved.isEmpty)
    }
}
