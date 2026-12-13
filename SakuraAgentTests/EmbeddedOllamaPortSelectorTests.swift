import Testing
import Foundation
@testable import SakuraAgent

struct EmbeddedOllamaPortSelectorTests {
    private func makeDefaults() -> UserDefaults { UserDefaults(suiteName: "PortSelectorTests.\(UUID().uuidString)")! }

    private func makeSelector(
        defaults: UserDefaults,
        taken: Set<Int> = [],
        answering: Set<Int> = []
    ) -> EmbeddedOllamaPortSelector {
        EmbeddedOllamaPortSelector(
            userID: 501,
            defaults: defaults,
            isPortFree: { !taken.contains($0) },
            isOllamaAnswering: { answering.contains($0) }
        )
    }

    @Test func usesTheUsersBasePortWhenItIsFree() {
        let defaults = makeDefaults()
        #expect(makeSelector(defaults: defaults).selectAndPersistPort() == 40_501)
        #expect(EmbeddedOllamaPortStore.persistedPort(defaults: defaults) == 40_501)
    }

    @Test func movesUpByAThousandWhenSomethingElseOwnsThePort() {
        let defaults = makeDefaults()
        #expect(makeSelector(defaults: defaults, taken: [40_501]).selectAndPersistPort() == 41_501)
    }

    @Test func keepsStepping() {
        let defaults = makeDefaults()
        #expect(makeSelector(defaults: defaults, taken: [40_501, 41_501, 42_501]).selectAndPersistPort() == 43_501)
    }

    @Test func wrapsInsideTheAllowedRange() {
        let defaults = makeDefaults()
        let selector = EmbeddedOllamaPortSelector(userID: 19_500, defaults: defaults)
        let candidates = selector.candidatePorts()
        #expect(candidates.first == 59_500)
        #expect(candidates[1] == 40_500) // 60,500 wraps back into the range
        #expect(candidates.allSatisfy { EmbeddedOllamaPortStore.portRange.contains($0) })
        #expect(Set(candidates).count == candidates.count)
    }

    @Test func prefersTheSavedPortAndMovesOnWhenItIsNowTaken() {
        let defaults = makeDefaults()
        EmbeddedOllamaPortStore.persist(42_501, defaults: defaults)

        #expect(makeSelector(defaults: defaults).selectAndPersistPort() == 42_501)
        #expect(makeSelector(defaults: defaults, taken: [42_501]).selectAndPersistPort() == 40_501)
        #expect(EmbeddedOllamaPortStore.persistedPort(defaults: defaults) == 40_501)
    }

    @Test func reusesOurOwnServerStillRunningOnTheSavedPort() {
        let defaults = makeDefaults()
        EmbeddedOllamaPortStore.persist(41_501, defaults: defaults)
        let selector = makeSelector(defaults: defaults, taken: [41_501], answering: [41_501])
        #expect(selector.selectAndPersistPort() == 41_501)
    }

    @Test func doesNotAdoptSomeoneElsesOllamaOnAnUnsavedPort() {
        let defaults = makeDefaults()
        // Base port is held by an Ollama that isn't ours (nothing saved), so skip it.
        #expect(makeSelector(defaults: defaults, taken: [40_501], answering: [40_501]).selectAndPersistPort() == 41_501)
    }

    @Test func fallsBackToTheFirstChoiceWhenEverythingIsTaken() {
        let defaults = makeDefaults()
        let selector = EmbeddedOllamaPortSelector(userID: 501, defaults: defaults, maxAttempts: 3, isPortFree: { _ in false }, isOllamaAnswering: { _ in false })
        #expect(selector.selectAndPersistPort() == 40_501)
    }

    @Test func ignoresASavedPortOutsideTheRange() {
        let defaults = makeDefaults()
        defaults.set(80, forKey: EmbeddedOllamaPortStore.defaultsKey)
        #expect(EmbeddedOllamaPortStore.persistedPort(defaults: defaults) == nil)
    }

    @Test func theChosenPortFlowsIntoTheServerAddress() {
        let paths = EmbeddedOllamaPaths(userID: 501, chosenPort: 43_501)
        #expect(paths.port == 43_501)
        #expect(paths.serverURL == URL(string: "http://127.0.0.1:43501")!)
        #expect(EmbeddedOllamaPaths(userID: 501, chosenPort: nil).port == 40_501)
    }

    @Test func realPortCheckSeesAListeningSocket() throws {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0 // let the system pick a free port
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bound = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        #expect(bound == 0)
        _ = listen(descriptor, 1)
        var assigned = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &assigned) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) } }
        let port = Int(UInt16(bigEndian: assigned.sin_port))

        #expect(!EmbeddedOllamaPortSelector.systemIsPortFree(port))
        // Nothing here speaks HTTP, so it must not be mistaken for Ollama.
        #expect(!EmbeddedOllamaPortSelector.systemIsOllamaAnswering(port))
    }
}
