import Foundation

nonisolated struct CloudHTTPRequest: Sendable {
    enum Method: String, Sendable { case get = "GET", post = "POST" }
    let method: Method
    let url: URL
    /// Non-secret headers only.
    let headers: [String: String]
    /// The API key, kept protected until the instant the URLRequest is built.
    var credential: CloudCredential? = nil
    let body: Data?
}

/// Which header carries the key and how it is written
/// (`Authorization: Bearer <key>`, `x-api-key: <key>`, ...).
nonisolated struct CloudCredential: Sendable {
    let headerName: String
    var valuePrefix = ""
    let secret: SecureString
}

/// The one seam the cloud clients use to reach the network, so request
/// building and response parsing are testable without any live call.
nonisolated protocol CloudHTTPTransport: Sendable {
    func send(_ request: CloudHTTPRequest) async throws -> (data: Data, statusCode: Int)
}

nonisolated struct URLSessionCloudHTTPTransport: CloudHTTPTransport {
    private let urlSession: URLSession

    init(timeout: TimeInterval = 120) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        self.urlSession = URLSession(configuration: configuration)
    }

    func send(_ request: CloudHTTPRequest) async throws -> (data: Data, statusCode: Int) {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method.rawValue
        urlRequest.httpBody = request.body
        for (name, value) in request.headers { urlRequest.setValue(value, forHTTPHeaderField: name) }
        // The only moment the key becomes a String: set on the request,
        // which is a local that is released when this call returns.
        request.credential?.secret.withRevealedString { plainKey in
            urlRequest.setValue((request.credential?.valuePrefix ?? "") + plainKey, forHTTPHeaderField: request.credential?.headerName ?? "")
        }
        let (data, response) = try await urlSession.data(for: urlRequest)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
