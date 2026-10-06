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
    private(set) var callCount = 0
    private let lock = NSLock()

    init(behavior: Behavior) {
        self.behavior = behavior
    }

    func search(query: String, maxResults: Int) async throws -> [SearchResult] {
        lock.lock()
        callCount += 1
        lock.unlock()

        switch behavior {
        case .reply(let results):
            return results
        case .fail:
            throw FakeRawWebSearchClientError.simulatedFailure
        }
    }
}
