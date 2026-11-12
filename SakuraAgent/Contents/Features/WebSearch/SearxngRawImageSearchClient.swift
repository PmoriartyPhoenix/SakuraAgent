import Foundation

/// Narrow seam for "run a raw image search", mirroring `RawWebSearchClient`.
nonisolated protocol RawImageSearchClient: Sendable {
    func searchImages(query: String, maxResults: Int) async throws -> [ImageSearchResult]
}

/// Calls the same private SearXNG instance as `SearxngRawWebSearchClient`,
/// but with `categories=images` so results carry an `img_src` rather than a
/// text snippet. Reuses `SearxngWebSearchError` — same client, same failure
/// modes (non-2xx response).
nonisolated struct SearxngRawImageSearchClient: RawImageSearchClient {
    private let transport: any SearxngTransport

    init(transport: any SearxngTransport) {
        self.transport = transport
    }

    func searchImages(query: String, maxResults: Int) async throws -> [ImageSearchResult] {
        let queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "categories", value: "images"),
        ]

        let (data, statusCode) = try await transport.get(path: "/search", queryItems: queryItems)
        guard (200...299).contains(statusCode) else {
            throw SearxngWebSearchError.requestFailed
        }

        struct RawResponse: Decodable {
            struct RawResult: Decodable {
                let title: String
                let url: String
                let imgSrc: String?
                let thumbnailSrc: String?

                enum CodingKeys: String, CodingKey {
                    case title, url
                    case imgSrc = "img_src"
                    case thumbnailSrc = "thumbnail_src"
                }
            }
            let results: [RawResult]
        }
        let decoded = try JSONDecoder().decode(RawResponse.self, from: data)
        return decoded.results.prefix(maxResults).compactMap { raw in
            guard
                let pageURL = URL(string: raw.url),
                let imageSrc = raw.imgSrc ?? raw.thumbnailSrc,
                let imageURL = URL(string: imageSrc)
            else { return nil }
            return ImageSearchResult(title: raw.title, pageURL: pageURL, imageURL: imageURL)
        }
    }
}
