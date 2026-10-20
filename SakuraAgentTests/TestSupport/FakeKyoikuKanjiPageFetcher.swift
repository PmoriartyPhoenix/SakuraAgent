import Foundation
@testable import SakuraAgent

/// A `KyoikuKanjiPageFetching` that never makes a real network call.
/// Behaviors are consumed in call order (one per `fetchPage` invocation, by
/// request `url`) so tests can exercise "MEXT fails, secondary succeeds"
/// without caring which URL happens to be tried first.
struct FakeKyoikuKanjiPageFetcher: KyoikuKanjiPageFetching {
    enum Behavior {
        case succeed(page: String)
        case fail
    }

    let behaviorsByURL: [URL: Behavior]

    func fetchPage(url: URL) async throws -> String {
        switch behaviorsByURL[url] ?? .fail {
        case .succeed(let page): return page
        case .fail: throw KyoikuKanjiFetchError.requestFailed
        }
    }
}
