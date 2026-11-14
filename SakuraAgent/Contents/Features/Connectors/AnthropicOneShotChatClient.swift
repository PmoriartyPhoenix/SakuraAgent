import Foundation

/// Anthropic's Messages API (`/v1/messages`). The key goes only in the
/// `x-api-key` header.
nonisolated struct AnthropicOneShotChatClient: CloudOneShotChatSending, CloudModelListing {
    private let apiKey: SecureString
    private let transport: any CloudHTTPTransport
    private let baseURL: URL

    init(apiKey: SecureString, transport: any CloudHTTPTransport = URLSessionCloudHTTPTransport(), baseURL: URL = ConnectorService.anthropic.baseURL!) {
        self.apiKey = apiKey
        self.transport = transport
        self.baseURL = baseURL
    }

    private var headers: [String: String] {
        ["anthropic-version": "2023-06-01", "content-type": "application/json"]
    }

    private var credential: CloudCredential { CloudCredential(headerName: "x-api-key", secret: apiKey) }

    func send(_ request: CloudChatRequest) async throws -> String {
        var content: [[String: Any]] = request.images.map { image in
            ["type": "image", "source": ["type": "base64", "media_type": CloudImageMIMEType.detect(image), "data": image.base64EncodedString()]]
        }
        content.append(["type": "text", "text": request.userPrompt])
        let body: [String: Any] = [
            "model": request.modelName,
            "max_tokens": request.maximumOutputTokens,
            "system": request.systemPrompt,
            "messages": [["role": "user", "content": content]],
        ]
        let response = try await transport.send(CloudHTTPRequest(
            method: .post,
            url: baseURL.appendingPathComponent("v1/messages"),
            headers: headers,
            credential: credential,
            body: try JSONSerialization.data(withJSONObject: body)
        ))
        try Self.requireSuccess(response)
        return try Self.parseReply(response.data)
    }

    func availableModelNames() async throws -> [String] {
        let response = try await transport.send(CloudHTTPRequest(method: .get, url: baseURL.appendingPathComponent("v1/models"), headers: headers, credential: credential, body: nil))
        try Self.requireSuccess(response)
        return try Self.parseModelNames(response.data)
    }

    static func requireSuccess(_ response: (data: Data, statusCode: Int)) throws {
        guard (200...299).contains(response.statusCode) else {
            throw CloudChatError.requestFailed(statusCode: response.statusCode, message: CloudErrorMessage.extract(from: response.data))
        }
    }

    static func parseReply(_ data: Data) throws -> String {
        guard
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let content = object["content"] as? [[String: Any]]
        else { throw CloudChatError.unreadableResponse }
        let text = content.compactMap { $0["text"] as? String }.joined()
        guard !text.isEmpty else { throw CloudChatError.unreadableResponse }
        return text
    }

    static func parseModelNames(_ data: Data) throws -> [String] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let models = object["data"] as? [[String: Any]] else {
            throw CloudChatError.unreadableResponse
        }
        return models.compactMap { $0["id"] as? String }
    }
}
