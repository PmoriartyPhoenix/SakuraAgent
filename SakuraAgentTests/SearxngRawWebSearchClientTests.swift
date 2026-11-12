import Testing
import Foundation
@testable import SakuraAgent

struct SearxngRawWebSearchClientTests {
    @Test func sendsQueryAndFormatByDefault() async throws {
        let json = #"{"results":[{"title":"A","url":"https://example.com","content":"snippet"}]}"#
        let transport = FakeSearxngTransport(behavior: .reply(data: Data(json.utf8), statusCode: 200))
        let client = SearxngRawWebSearchClient(transport: transport)

        let results = try await client.search(query: "cats", maxResults: 10)

        #expect(results.count == 1)
        #expect(results[0].title == "A")
        #expect(results[0].url == URL(string: "https://example.com"))
        #expect(transport.invocations.count == 1)
        let queryItems = transport.invocations[0].queryItems
        #expect(queryItems.contains(URLQueryItem(name: "q", value: "cats")))
        #expect(queryItems.contains(URLQueryItem(name: "format", value: "json")))
        #expect(!queryItems.contains { $0.name == "engines" })
        #expect(!queryItems.contains { $0.name == "categories" })
    }

    @Test func engineListWinsOverCategoriesWhenBothArePresent() async throws {
        let transport = FakeSearxngTransport(behavior: .reply(data: Data(#"{"results":[]}"#.utf8), statusCode: 200))
        let client = SearxngRawWebSearchClient(transport: transport, engines: ["bing", "duckduckgo"])

        _ = try await client.search(query: "dogs", maxResults: 5, categories: ["images"])

        let queryItems = transport.invocations[0].queryItems
        #expect(queryItems.contains(URLQueryItem(name: "engines", value: "bing,duckduckgo")))
        #expect(!queryItems.contains { $0.name == "categories" })
    }

    @Test func categoriesAreSentWhenNoEnginesAreSelected() async throws {
        let transport = FakeSearxngTransport(behavior: .reply(data: Data(#"{"results":[]}"#.utf8), statusCode: 200))
        let client = SearxngRawWebSearchClient(transport: transport)

        _ = try await client.search(query: "dogs", maxResults: 5, categories: ["images", "videos"])

        let queryItems = transport.invocations[0].queryItems
        #expect(queryItems.contains(URLQueryItem(name: "categories", value: "images,videos")))
    }

    @Test func nonSuccessStatusCodeThrows() async throws {
        let transport = FakeSearxngTransport(behavior: .reply(data: Data(), statusCode: 500))
        let client = SearxngRawWebSearchClient(transport: transport)

        await #expect(throws: SearxngWebSearchError.requestFailed) {
            _ = try await client.search(query: "cats", maxResults: 5)
        }
    }

    @Test func resultsAreCappedAtMaxResults() async throws {
        let json = #"{"results":[{"title":"A","url":"https://a.example","content":""},{"title":"B","url":"https://b.example","content":""}]}"#
        let transport = FakeSearxngTransport(behavior: .reply(data: Data(json.utf8), statusCode: 200))
        let client = SearxngRawWebSearchClient(transport: transport)

        let results = try await client.search(query: "cats", maxResults: 1)

        #expect(results.count == 1)
        #expect(results[0].title == "A")
    }
}
