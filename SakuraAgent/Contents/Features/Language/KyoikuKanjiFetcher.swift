import Foundation

nonisolated enum KyoikuKanjiFetchError: Error, Equatable {
    case requestFailed
    case decodingFailed
}

/// Narrow seam for "download one reference page's raw HTML/text" so
/// `KyoikuKanjiFetcher` is testable without a real network call.
nonisolated protocol KyoikuKanjiPageFetching: Sendable {
    func fetchPage(url: URL) async throws -> String
}

/// Real implementation — a real `URLSession` GET, deliberately left
/// untested, same pattern as every other real network client in this
/// codebase (`OllamaRouterInferenceClient`, `URLSessionOllamaHTTPTransport`,
/// …): the logic layer above it is tested against a fake instead.
nonisolated struct URLSessionKyoikuKanjiPageFetcher: KyoikuKanjiPageFetching {
    private let urlSession: URLSession

    init(timeout: TimeInterval = 10) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        self.urlSession = URLSession(configuration: configuration)
    }

    func fetchPage(url: URL) async throws -> String {
        let (data, response) = try await urlSession.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw KyoikuKanjiFetchError.requestFailed
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw KyoikuKanjiFetchError.decodingFailed
        }
        return text
    }
}

/// Fetches and caches the kyōiku-kanji-by-grade reference table so
/// `KanjiGradeLevel.systemPromptInstruction` can restrict a Japanese reply
/// to a literal, real character list instead of just trusting the model's
/// own knowledge of which kanji belong to which grade.
///
/// Tries a configurable primary source first (`KyoikuKanjiSourceSettingsStore`,
/// defaulting to MEXT's own curriculum-guideline page, 文部科学省 — the
/// source every kanji-by-grade list is ultimately derived from), falling
/// back to a fixed, un-configurable secondary reference site if the primary
/// source can't be fetched or parsed. Either result is run through
/// `KyoikuKanjiValidator` before being cached — a source that parses to
/// something implausible is discarded exactly like a source that failed to
/// fetch at all, rather than ever caching data that might be silently wrong.
nonisolated struct KyoikuKanjiFetcher {
    /// Kept as a settled, well-known name (and still referenced by tests)
    /// even though it's really just `KyoikuKanjiSourceSettingsStore`'s
    /// default — the URL itself hasn't changed.
    static let mextURL = KyoikuKanjiSourceSettingsStore.defaultPrimaryURL
    static let secondarySourceURL = URL(string: "https://www.kanji-link.com/en/kanji/grade/")!

    private let pageFetcher: any KyoikuKanjiPageFetching
    private let primaryURL: URL
    private let cache: KyoikuKanjiCache

    init(
        pageFetcher: any KyoikuKanjiPageFetching = URLSessionKyoikuKanjiPageFetcher(),
        primaryURL: URL = KyoikuKanjiSourceSettingsStore().primaryURL,
        cache: KyoikuKanjiCache = KyoikuKanjiCache()
    ) {
        self.pageFetcher = pageFetcher
        self.primaryURL = primaryURL
        self.cache = cache
    }

    /// Does nothing if already cached. Never throws — a failure here should
    /// never block or fail startup (plan: "not required to pass startup");
    /// callers just get `false` and `KanjiGradeLevel` falls back to a
    /// generic instruction.
    @discardableResult
    func fetchAndCacheIfNeeded() async -> Bool {
        if cache.kanjiByGrade != nil { return true }

        if let fromPrimary = await fetchAndValidate(url: primaryURL) {
            cache.setKanjiByGrade(fromPrimary)
            return true
        }
        if let fromSecondary = await fetchAndValidate(url: Self.secondarySourceURL) {
            cache.setKanjiByGrade(fromSecondary)
            return true
        }
        return false
    }

    private func fetchAndValidate(url: URL) async -> [Int: String]? {
        guard let page = try? await pageFetcher.fetchPage(url: url) else { return nil }
        let parsed = KyoikuKanjiParser.parseGradesFromHTML(page)
        guard KyoikuKanjiValidator.isPlausible(parsed) else { return nil }
        return parsed
    }
}
