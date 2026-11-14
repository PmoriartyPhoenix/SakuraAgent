import Foundation

/// Chat Completions (`/v1/chat/completions`) for OpenAI and for providers
/// that speak the same protocol, such as Kimi (Moonshot). The key goes only
/// in the `Authorization` header.
nonisolated struct OpenAICompatibleOneShotChatClient: CloudOneShotChatSending, CloudModelListing {
    private let apiKey: SecureString
    private let baseURL: URL
    private let transport: any CloudHTTPTransport

    init(apiKey: SecureString, baseURL: URL, transport: any CloudHTTPTransport = URLSessionCloudHTTPTransport()) {
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.transport = transport
    }

    private var headers: [String: String] {
        ["content-type": "application/json"]
    }

    private var credential: CloudCredential { CloudCredential(headerName: "Authorization", valuePrefix: "Bearer ", secret: apiKey) }

    func send(_ request: CloudChatRequest) async throws -> String {
        var userContent: [[String: Any]] = [["type": "text", "text": request.userPrompt]]
        for image in request.images {
            let dataURL = "data:\(CloudImageMIMEType.detect(image));base64,\(image.base64EncodedString())"
            userContent.append(["type": "image_url", "image_url": ["url": dataURL]])
        }
        let body: [String: Any] = [
            "model": request.modelName,
            "max_tokens": request.maximumOutputTokens,
            "messages": [
                ["role": "system", "content": request.systemPrompt],
                ["role": "user", "content": userContent],
            ],
        ]
        let response = try await transport.send(CloudHTTPRequest(
            method: .post,
            url: baseURL.appendingPathComponent("v1/chat/completions"),
            headers: headers,
            credential: credential,
            body: try JSONSerialization.data(withJSONObject: body)
        ))
        try AnthropicOneShotChatClient.requireSuccess(response)
        return try Self.parseReply(response.data)
    }

    func availableModelNames() async throws -> [String] {
        let response = try await transport.send(CloudHTTPRequest(method: .get, url: baseURL.appendingPathComponent("v1/models"), headers: headers, credential: credential, body: nil))
        try AnthropicOneShotChatClient.requireSuccess(response)
        return try AnthropicOneShotChatClient.parseModelNames(response.data)
    }

    static func parseReply(_ data: Data) throws -> String {
        guard
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = object["choices"] as? [[String: Any]],
            let message = choices.first?["message"] as? [String: Any],
            let text = message["content"] as? String, !text.isEmpty
        else { throw CloudChatError.unreadableResponse }
        return text
    }
}
