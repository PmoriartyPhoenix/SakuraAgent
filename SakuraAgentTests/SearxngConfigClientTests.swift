import Testing
import Foundation
@testable import SakuraAgent

struct SearxngConfigClientTests {
    @Test func decodesCategoriesAndEngines() async throws {
        let json = #"""
        {"categories":["general","images"],"engines":[{"name":"bing","categories":["general"],"enabled":true}]}
        """#
        let transport = FakeSearxngTransport(behavior: .reply(data: Data(json.utf8), statusCode: 200))
        let client = SearxngConfigClient(transport: transport)

        let config = try await client.fetchConfig()

        #expect(config.categories == ["general", "images"])
        #expect(config.engines == [SearxngConfigClient.EngineInfo(name: "bing", categories: ["general"], enabled: true)])
        #expect(transport.invocations == [FakeSearxngTransport.Invocation(path: "/config", queryItems: [])])
    }

    @Test func nonSuccessStatusCodeThrows() async throws {
        let transport = FakeSearxngTransport(behavior: .reply(data: Data(), statusCode: 503))
        let client = SearxngConfigClient(transport: transport)

        await #expect(throws: SearxngConfigError.requestFailed) {
            _ = try await client.fetchConfig()
        }
    }
}
