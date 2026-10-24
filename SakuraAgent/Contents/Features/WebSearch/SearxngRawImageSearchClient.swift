import Foundation

/// Narrow seam for "run a raw image search", mirroring `RawWebSearchClient`.
nonisolated protocol RawImageSearchClient: Sendable {
    func searchImages(query: String, maxResults: Int) async throws -> [ImageSearchResult]
}

/// Calls the same self-hosted SearXNG instance as `SearxngRawWebSearchClient`,
/// but with `categories=images` so results carry an `img_src` rather than a
/// text snippet. Reuses `SearxngWebSearchError` — same client, same failure
/// modes (bad query URL, non-2xx response).
nonisolated struct SearxngRawImageSearchClient: RawImageSearchClient {
    private let baseURL: URL
    private let urlSession: URLSession

    init(baseURL: URL, timeout: TimeInterval = 10) {
        self.baseURL = baseURL
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        self.urlSession = URLSession(configuration: configuration)
    }

    func searchImages(query: String, maxResults: Int) async throws -> [ImageSearchResult] {
        var components = URLComponents(url: baseURL.appendingPathComponent("search"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "categories", value: "images"),
        ]
        guard let url = components?.url else {
            throw SearxngWebSearchError.invalidQuery
        }

        let (data, response) = try await urlSession.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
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
