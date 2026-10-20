import Foundation
@testable import SakuraAgent

/// An `OllamaHTTPTransport` that never makes a real HTTP call. Records every
/// request it's asked to perform so tests can assert on exact request-body
/// contents (e.g. the `keep_alive` value sent per step).
///
/// Records synchronously under a lock rather than hopping through an actor —
/// same rationale as `FakeProcessRunner`: an actor-based recorder would race
/// against the test's own read of `capturedRequests`.
final class FakeOllamaHTTPTransport: OllamaHTTPTransport, @unchecked Sendable {
    enum DataBehavior {
        case respond(data: Data, statusCode: Int)
        case fail
    }

    private let lock = NSLock()
    private var _capturedRequests: [URLRequest] = []
    var capturedRequests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return _capturedRequests
    }

    /// Consumed in order, one per call to `data(for:)` — the manager calls
    /// this once for the routing step and once for the answer step, so
    /// tests give two behaviors to tell them apart. Calls beyond the list's
    /// length repeat the last entry.
    let dataBehaviors: [DataBehavior]
    /// Raw NDJSON lines (already UTF-8-encoded) to yield from `streamLines`.
    let streamLines_: [Data]
    let streamShouldFail: Bool

    init(
        dataBehaviors: [DataBehavior] = [.respond(data: Data(), statusCode: 200)],
        streamLines: [Data] = [],
        streamShouldFail: Bool = false
    ) {
        self.dataBehaviors = dataBehaviors
        self.streamLines_ = streamLines
        self.streamShouldFail = streamShouldFail
    }

    /// Does the actual locking in a plain (non-`async`) function — calling
    /// `NSLock.lock()`/`unlock()` directly inside an `async` function body
    /// is flagged under Swift 6's strict concurrency checking, even though
    /// nothing here ever suspends while holding the lock.
    private func recordRequest(_ request: URLRequest) -> Int {
        lock.lock()
        defer { lock.unlock() }
        _capturedRequests.append(request)
        return _capturedRequests.count - 1
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let callIndex = recordRequest(request)

        let behavior = dataBehaviors[min(callIndex, dataBehaviors.count - 1)]
        switch behavior {
        case .respond(let data, let statusCode):
            let response = HTTPURLResponse(url: request.url!, statusCode: statusCode, httpVersion: nil, headerFields: nil)!
            return (data, response)
        case .fail:
            throw OllamaChatManagerError.requestFailed
        }
    }

    func streamLines(for request: URLRequest) -> AsyncThrowingStream<Data, Error> {
        _ = recordRequest(request)

        return AsyncThrowingStream { continuation in
            if streamShouldFail {
                continuation.finish(throwing: OllamaChatManagerError.requestFailed)
                return
            }
            for line in streamLines_ {
                continuation.yield(line)
            }
            continuation.finish()
        }
    }
}
