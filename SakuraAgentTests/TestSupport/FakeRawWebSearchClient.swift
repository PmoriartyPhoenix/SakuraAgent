import Foundation
@testable import SakuraAgent

enum FakeRawWebSearchClientError: Error {
    case simulatedFailure
}

/// A `RawWebSearchClient` that never makes a real HTTP call.
final class FakeRawWebSearchClient: RawWebSearchClient, @unchecked Sendable {
    enum Behavior {
        case reply([SearchResult])
        case fail
    }

    let behavior: Behavior
    private let lock = NSLock()
    private var _callCount = 0
    private var _lastCategories: Set<String> = []
    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _callCount
    }
    var lastCategories: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return _lastCategories
    }

    init(behavior: Behavior) {
        self.behavior = behavior
    }

    /// Does the actual locking in a plain (non-`async`) function — calling
    /// `NSLock.lock()`/`unlock()` directly inside an `async` function body
    /// is flagged under Swift 6's strict concurrency checking, same as
    /// `FakeOllamaHTTPTransport`'s `recordRequest`.
    private func recordCall(categories: Set<String>) {
        lock.lock()
        defer { lock.unlock() }
        _callCount += 1
        _lastCategories = categories
    }

    func search(query: String, maxResults: Int, categories: Set<String>) async throws -> [SearchResult] {
        recordCall(categories: categories)

        switch behavior {
        case .reply(let results):
            return results
        case .fail:
            throw FakeRawWebSearchClientError.simulatedFailure
        }
    }
}
