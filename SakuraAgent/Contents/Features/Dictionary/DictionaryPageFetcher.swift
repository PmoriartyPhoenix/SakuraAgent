import Foundation

nonisolated enum DictionaryFetchError: Error, Equatable {
    case requestFailed
    case decompressionFailed
}

/// Narrow seam for "download one dataset's raw `.gz` bytes" — mirrors
/// `KyoikuKanjiPageFetching`, but binary (`Data`, not `String`), since
/// these are gzipped XML, not HTML.
nonisolated protocol DictionaryPageFetching: Sendable {
    func fetchData(url: URL) async throws -> Data
}

/// Real implementation — a plain `URLSession` GET, deliberately untested,
/// same "real network client, logic layer tested against a fake instead"
/// convention as every other one in this codebase.
nonisolated struct URLSessionDictionaryPageFetcher: DictionaryPageFetching {
    private let urlSession: URLSession

    init(timeout: TimeInterval = 60) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        self.urlSession = URLSession(configuration: configuration)
    }

    func fetchData(url: URL) async throws -> Data {
        let (data, response) = try await urlSession.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw DictionaryFetchError.requestFailed
        }
        return data
    }
}
