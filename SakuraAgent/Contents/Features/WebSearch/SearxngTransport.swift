import Foundation
import Network

nonisolated enum SearxngTransportError: Error, Equatable {
    case timedOut
    case connectionFailed(String)
    case malformedResponse
}

/// A GET-only HTTP transport the SearXNG clients (`SearxngRawWebSearchClient`,
/// `SearxngRawImageSearchClient`, `SearxngConfigClient`) use instead of
/// talking to `URLSession` directly. The app's SearXNG instance is a private
/// child process reachable only over a Unix domain socket
/// (`UnixSocketHTTPTransport`, below) — `URLSession` can't dial one of those,
/// so this seam exists to keep the clients themselves transport-agnostic and
/// testable against `FakeSearxngTransport`.
nonisolated protocol SearxngTransport: Sendable {
    func get(path: String, queryItems: [URLQueryItem]) async throws -> (data: Data, statusCode: Int)
}

/// Speaks raw HTTP/1.1 over an `NWConnection` to a Unix domain socket, since
/// `URLSession` has no notion of one. Every request sends `Connection:
/// close`, so the server closes its write side once the response is fully
/// sent — that lets this read until EOF and only then parse the response,
/// rather than needing to track `Content-Length` incrementally.
nonisolated struct UnixSocketHTTPTransport: SearxngTransport {
    private let socketPath: String
    private let timeout: TimeInterval

    init(socketPath: String, timeout: TimeInterval = 10) {
        self.socketPath = socketPath
        self.timeout = timeout
    }

    func get(path: String, queryItems: [URLQueryItem]) async throws -> (data: Data, statusCode: Int) {
        var components = URLComponents()
        components.path = path
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let encodedPath = components.percentEncodedPath.isEmpty ? nil : components.percentEncodedPath else {
            throw SearxngTransportError.malformedResponse
        }
        let requestTarget = components.percentEncodedQuery.map { "\(encodedPath)?\($0)" } ?? encodedPath
        guard let requestData = "GET \(requestTarget) HTTP/1.1\r\nHost: searxng\r\nConnection: close\r\n\r\n".data(using: .utf8) else {
            throw SearxngTransportError.malformedResponse
        }

        let connection = NWConnection(to: .unix(path: socketPath), using: .tcp)
        defer { connection.cancel() }

        return try await withThrowingTaskGroup(of: (data: Data, statusCode: Int).self) { group in
            group.addTask {
                try await Self.performRequest(connection: connection, requestData: requestData)
            }
            group.addTask {
                try await Task.sleep(for: .seconds(timeout))
                // Cancelling the connection is what unblocks `performRequest`: its
                // continuation ignores task cancellation, and a task group waits for
                // every child, so without this a stalled connection hung forever.
                connection.cancel()
                throw SearxngTransportError.timedOut
            }
            guard let result = try await group.next() else {
                throw SearxngTransportError.timedOut
            }
            group.cancelAll()
            return result
        }
    }

    private static func performRequest(connection: NWConnection, requestData: Data) async throws -> (data: Data, statusCode: Int) {
        try await withCheckedThrowingContinuation { continuation in
            var hasResumed = false
            let resume: (Result<(data: Data, statusCode: Int), Error>) -> Void = { result in
                guard !hasResumed else { return }
                hasResumed = true
                continuation.resume(with: result)
            }

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(content: requestData, completion: .contentProcessed { error in
                        if let error {
                            resume(.failure(SearxngTransportError.connectionFailed("\(error)")))
                            return
                        }
                        receiveUntilClosed(connection: connection, buffer: Data(), resume: resume)
                    })
                case .failed(let error):
                    resume(.failure(SearxngTransportError.connectionFailed("\(error)")))
                case .waiting(let error):
                    // The socket file doesn't exist yet (or refuses): `NWConnection`
                    // parks in `.waiting` and keeps retrying silently. Fail now so the
                    // caller's own retry loop (e.g. the start-up health poll) can run.
                    resume(.failure(SearxngTransportError.connectionFailed("\(error)")))
                case .cancelled:
                    resume(.failure(SearxngTransportError.connectionFailed("connection cancelled")))
                default:
                    break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
        }
    }

    private static func receiveUntilClosed(
        connection: NWConnection,
        buffer: Data,
        resume: @escaping (Result<(data: Data, statusCode: Int), Error>) -> Void
    ) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { content, _, isComplete, error in
            var nextBuffer = buffer
            if let content {
                nextBuffer.append(content)
            }
            if let error {
                resume(.failure(SearxngTransportError.connectionFailed("\(error)")))
                return
            }
            if isComplete {
                resume(Result { try HTTPResponseParser.parse(nextBuffer) })
                return
            }
            receiveUntilClosed(connection: connection, buffer: nextBuffer, resume: resume)
        }
    }
}

/// Parses a complete, unbuffered HTTP/1.1 response read to EOF — only what
/// `UnixSocketHTTPTransport` needs, not a general-purpose HTTP parser.
nonisolated enum HTTPResponseParser {
    static func parse(_ raw: Data) throws -> (data: Data, statusCode: Int) {
        guard let headerEndRange = raw.range(of: Data("\r\n\r\n".utf8)) else {
            throw SearxngTransportError.malformedResponse
        }
        let headerData = raw[..<headerEndRange.lowerBound]
        let bodyData = Data(raw[headerEndRange.upperBound...])
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            throw SearxngTransportError.malformedResponse
        }
        let lines = headerText.components(separatedBy: "\r\n")
        guard
            let statusLine = lines.first,
            case let statusParts = statusLine.split(separator: " ", maxSplits: 2),
            statusParts.count >= 2,
            let statusCode = Int(statusParts[1])
        else {
            throw SearxngTransportError.malformedResponse
        }

        let isChunked = lines.dropFirst().contains {
            let lower = $0.lowercased()
            return lower.hasPrefix("transfer-encoding:") && lower.contains("chunked")
        }
        let body = isChunked ? try dechunk(bodyData) : bodyData
        return (body, statusCode)
    }

    private static func dechunk(_ data: Data) throws -> Data {
        var result = Data()
        var index = data.startIndex
        while index < data.endIndex {
            guard let lineEnd = data.range(of: Data("\r\n".utf8), in: index..<data.endIndex) else {
                throw SearxngTransportError.malformedResponse
            }
            guard
                let sizeString = String(data: data[index..<lineEnd.lowerBound], encoding: .utf8),
                let chunkSize = Int(sizeString.split(separator: ";")[0], radix: 16)
            else {
                throw SearxngTransportError.malformedResponse
            }
            if chunkSize == 0 { break }
            let chunkStart = lineEnd.upperBound
            guard let chunkEnd = data.index(chunkStart, offsetBy: chunkSize, limitedBy: data.endIndex) else {
                throw SearxngTransportError.malformedResponse
            }
            result.append(data[chunkStart..<chunkEnd])
            guard let afterChunk = data.index(chunkEnd, offsetBy: 2, limitedBy: data.endIndex) else {
                throw SearxngTransportError.malformedResponse
            }
            index = afterChunk
        }
        return result
    }
}
