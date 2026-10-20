import Foundation

/// Narrow seam for "perform this HTTP request, get back raw data or a line
/// stream" so `OllamaChatManager` is fully testable without a real network
/// call — matching every other Ollama client in this codebase, where the
/// real `URLSession`-backed implementation is deliberately left untested and
/// the logic layer above it is tested against a fake conforming to this
/// protocol instead.
nonisolated protocol OllamaHTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
    /// One element per newline-delimited JSON chunk of a streamed Ollama
    /// response, already split on line boundaries so the caller only needs
    /// to `JSONDecoder().decode` each element.
    func streamLines(for request: URLRequest) -> AsyncThrowingStream<Data, Error>
}

nonisolated struct URLSessionOllamaHTTPTransport: OllamaHTTPTransport {
    private let urlSession: URLSession

    init(urlSession: URLSession = .shared) {
        self.urlSession = urlSession
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await urlSession.data(for: request)
    }

    func streamLines(for request: URLRequest) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await urlSession.bytes(for: request)
                    guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                        continuation.finish(throwing: OllamaChatManagerError.requestFailed)
                        return
                    }
                    for try await line in bytes.lines {
                        guard let data = line.data(using: .utf8), !data.isEmpty else { continue }
                        continuation.yield(data)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
