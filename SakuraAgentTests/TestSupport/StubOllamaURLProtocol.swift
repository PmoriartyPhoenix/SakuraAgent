import Foundation

/// Answers Ollama `/api/chat` requests in tests without a server. Each test registers a
/// reply under its own unique host, so tests running in parallel never see each other's
/// requests, and reads back the request bodies that host received.
final class StubOllamaURLProtocol: URLProtocol, @unchecked Sendable {
    struct Reply {
        var statusCode: Int = 200
        var body: Data
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var repliesByHost: [String: Reply] = [:]
    nonisolated(unsafe) private static var requestBodiesByHost: [String: [[String: Any]]] = [:]

    /// A fresh base URL whose requests this stub will answer with `reply`.
    static func register(reply: Reply) -> URL {
        let host = "stub-\(UUID().uuidString.lowercased()).test"
        lock.withLock { repliesByHost[host] = reply }
        return URL(string: "http://\(host)")!
    }

    /// A 200 reply whose chat message content is `content`.
    static func registerChatReply(content: String) -> URL {
        let json = try! JSONSerialization.data(withJSONObject: ["message": ["role": "assistant", "content": content]])
        return register(reply: Reply(body: json))
    }

    /// The decoded JSON bodies sent to `baseURL`'s host, oldest first.
    static func requestBodies(for baseURL: URL) -> [[String: Any]] {
        lock.withLock { requestBodiesByHost[baseURL.host() ?? ""] ?? [] }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host() else { return false }
        return lock.withLock { repliesByHost[host] != nil }
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host(),
              let reply = Self.lock.withLock({ Self.repliesByHost[host] })
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        if let body = Self.bodyData(of: request),
           let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
            Self.lock.withLock { Self.requestBodiesByHost[host, default: []].append(json) }
        }
        let response = HTTPURLResponse(url: url, statusCode: reply.statusCode, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    /// `URLSession` hands protocols the body as a stream, not `httpBody`.
    private static func bodyData(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
