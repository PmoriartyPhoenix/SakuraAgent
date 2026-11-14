import Foundation

/// Google's Gemini `generateContent` REST endpoint. Written in-app because
/// the community Swift SDKs found (atacan/GoogleGenerativeLanguage,
/// GeminiKit, Sophon, Firebase AI Logic) each add a sizeable dependency
/// tree — an OpenAPI runtime or all of Firebase — for the single endpoint
/// needed here. The key goes only in the `x-goog-api-key` header.
nonisolated struct GeminiOneShotChatClient: CloudOneShotChatSending, CloudModelListing {
    private let apiKey: SecureString
    private let baseURL: URL
    private let transport: any CloudHTTPTransport

    init(apiKey: SecureString, transport: any CloudHTTPTransport = URLSessionCloudHTTPTransport(), baseURL: URL = ConnectorService.gemini.baseURL!) {
        self.apiKey = apiKey
        self.transport = transport
        self.baseURL = baseURL
    }

    private var headers: [String: String] {
        ["content-type": "application/json"]
    }

    private var credential: CloudCredential { CloudCredential(headerName: "x-goog-api-key", secret: apiKey) }

    func send(_ request: CloudChatRequest) async throws -> String {
        var parts: [[String: Any]] = [["text": request.userPrompt]]
        for image in request.images {
            parts.append(["inline_data": ["mime_type": CloudImageMIMEType.detect(image), "data": image.base64EncodedString()]])
        }
        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": request.systemPrompt]]],
            "contents": [["role": "user", "parts": parts]],
            "generationConfig": ["maxOutputTokens": request.maximumOutputTokens],
        ]
        let response = try await transport.send(CloudHTTPRequest(
            method: .post,
            url: baseURL.appendingPathComponent("v1beta/models/\(request.modelName):generateContent"),
            headers: headers,
            credential: credential,
            body: try JSONSerialization.data(withJSONObject: body)
        ))
        try AnthropicOneShotChatClient.requireSuccess(response)
        return try Self.parseReply(response.data)
    }

    func availableModelNames() async throws -> [String] {
        let response = try await transport.send(CloudHTTPRequest(method: .get, url: baseURL.appendingPathComponent("v1beta/models"), headers: headers, credential: credential, body: nil))
        try AnthropicOneShotChatClient.requireSuccess(response)
        return try Self.parseModelNames(response.data)
    }

    static func parseReply(_ data: Data) throws -> String {
        guard
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let candidates = object["candidates"] as? [[String: Any]],
            let content = candidates.first?["content"] as? [String: Any],
            let parts = content["parts"] as? [[String: Any]]
        else { throw CloudChatError.unreadableResponse }
        let text = parts.compactMap { $0["text"] as? String }.joined()
        guard !text.isEmpty else { throw CloudChatError.unreadableResponse }
        return text
    }

    /// Gemini reports names as `models/gemini-2.5-flash`; strip the prefix.
    static func parseModelNames(_ data: Data) throws -> [String] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let models = object["models"] as? [[String: Any]] else {
            throw CloudChatError.unreadableResponse
        }
        return models.compactMap { ($0["name"] as? String)?.replacingOccurrences(of: "models/", with: "") }
    }
}
