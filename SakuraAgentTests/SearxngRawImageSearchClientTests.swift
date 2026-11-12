import Testing
import Foundation
@testable import SakuraAgent

struct SearxngRawImageSearchClientTests {
    @Test func sendsImagesCategoryAndParsesImgSrc() async throws {
        let json = #"{"results":[{"title":"Cat","url":"https://example.com/page","img_src":"https://example.com/cat.jpg"}]}"#
        let transport = FakeSearxngTransport(behavior: .reply(data: Data(json.utf8), statusCode: 200))
        let client = SearxngRawImageSearchClient(transport: transport)

        let results = try await client.searchImages(query: "cats", maxResults: 10)

        #expect(results.count == 1)
        #expect(results[0].pageURL == URL(string: "https://example.com/page"))
        #expect(results[0].imageURL == URL(string: "https://example.com/cat.jpg"))
        #expect(transport.invocations[0].queryItems.contains(URLQueryItem(name: "categories", value: "images")))
    }

    @Test func fallsBackToThumbnailSrcWhenImgSrcIsMissing() async throws {
        let json = #"{"results":[{"title":"Cat","url":"https://example.com/page","thumbnail_src":"https://example.com/thumb.jpg"}]}"#
        let transport = FakeSearxngTransport(behavior: .reply(data: Data(json.utf8), statusCode: 200))
        let client = SearxngRawImageSearchClient(transport: transport)

        let results = try await client.searchImages(query: "cats", maxResults: 10)

        #expect(results.count == 1)
        #expect(results[0].imageURL == URL(string: "https://example.com/thumb.jpg"))
    }

    @Test func nonSuccessStatusCodeThrows() async throws {
        let transport = FakeSearxngTransport(behavior: .reply(data: Data(), statusCode: 404))
        let client = SearxngRawImageSearchClient(transport: transport)

        await #expect(throws: SearxngWebSearchError.requestFailed) {
            _ = try await client.searchImages(query: "cats", maxResults: 10)
        }
    }
}
