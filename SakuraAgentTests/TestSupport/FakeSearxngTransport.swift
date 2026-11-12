import Foundation
@testable import SakuraAgent

/// A `SearxngTransport` that never touches a real socket: records every
/// request and replies with a canned response or throws a canned error.
/// Records synchronously under a lock — see `FakeProcessRunner` for why.
final class FakeSearxngTransport: SearxngTransport, @unchecked Sendable {
    struct Invocation: Equatable {
        let path: String
        let queryItems: [URLQueryItem]
    }

    enum Behavior {
        case reply(data: Data, statusCode: Int)
        case fail
    }

    private let lock = NSLock()
    private var _invocations: [Invocation] = []
    var invocations: [Invocation] {
        lock.lock()
        defer { lock.unlock() }
        return _invocations
    }

    private let behavior: Behavior

    init(behavior: Behavior) {
        self.behavior = behavior
    }

    func get(path: String, queryItems: [URLQueryItem]) async throws -> (data: Data, statusCode: Int) {
        lock.lock()
        _invocations.append(Invocation(path: path, queryItems: queryItems))
        lock.unlock()
        switch behavior {
        case .reply(let data, let statusCode):
            return (data, statusCode)
        case .fail:
            throw SearxngTransportError.connectionFailed("simulated failure")
        }
    }
}
