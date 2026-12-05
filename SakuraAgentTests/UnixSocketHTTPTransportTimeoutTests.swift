import Testing
import Foundation
@testable import SakuraAgent

struct UnixSocketHTTPTransportTimeoutTests {
    /// Regression: a socket that doesn't exist yet used to leave the connection
    /// parked in `.waiting` forever, which hung the search engine's start-up
    /// health poll (and its progress circle) indefinitely.
    @Test func aMissingSocketFailsPromptlyInsteadOfHanging() async {
        let missingPath = FileManager.default.temporaryDirectory.appendingPathComponent("missing-\(UUID().uuidString).sock").path
        let transport = UnixSocketHTTPTransport(socketPath: missingPath, timeout: 3)
        let start = Date()

        await #expect(throws: SearxngTransportError.self) {
            _ = try await transport.get(path: "/healthz", queryItems: [])
        }

        // The transport's own timeout is 3 s; the margin keeps a slow, shared CI runner from failing
        // this. The regression it guards against is hanging forever.
        #expect(Date().timeIntervalSince(start) < 15)
    }
}
