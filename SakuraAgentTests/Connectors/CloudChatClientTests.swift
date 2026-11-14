import Foundation
import Testing
@testable import SakuraAgent

/// Records the request it receives and replies with a canned response.
nonisolated final class FakeCloudHTTPTransport: CloudHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var recordedRequests: [CloudHTTPRequest] = []
    let responseData: Data
    let responseStatusCode: Int

    init(json: String, statusCode: Int = 200) {
        self.responseData = Data(json.utf8)
        self.responseStatusCode = statusCode
    }

    var lastRequest: CloudHTTPRequest? { lock.withLock { recordedRequests.last } }

    func send(_ request: CloudHTTPRequest) async throws -> (data: Data, statusCode: Int) {
        lock.withLock { recordedRequests.append(request) }
        return (responseData, responseStatusCode)
    }
}

nonisolated struct FakeConnectorKeys: ConnectorKeyProviding {
    var keys: [ConnectorService: String] = [:]
    func apiKey(for service: ConnectorService) -> SecureString? { keys[service].map { SecureString($0) } }
}

private func bodyObject(_ request: CloudHTTPRequest?) -> [String: Any] {
    guard let body = request?.body else { return [:] }
    return (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
}

private func revealedCredential(_ request: CloudHTTPRequest) -> String? {
    request.credential?.secret.withRevealedString { $0 }
}

private let sampleRequest = CloudChatRequest(systemPrompt: "sys", userPrompt: "hello", modelName: "m1")
private let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0])

struct CloudChatClientTests {
    @Test func anthropicBuildsRequestAndParsesReply() async throws {
        let transport = FakeCloudHTTPTransport(json: #"{"content":[{"type":"text","text":"hi "},{"type":"text","text":"there"}]}"#)
        let client = AnthropicOneShotChatClient(apiKey: SecureString("secret"), transport: transport)
        let reply = try await client.send(CloudChatRequest(systemPrompt: "sys", userPrompt: "hello", modelName: "m1", images: [pngBytes]))
        #expect(reply == "hi there")
        let request = try #require(transport.lastRequest)
        #expect(request.url.path == "/v1/messages")
        #expect(revealedCredential(request) == "secret")
        #expect(request.credential?.headerName == "x-api-key")
        #expect(request.headers.values.allSatisfy { $0 != "secret" })
        #expect(request.headers["anthropic-version"] == "2023-06-01")
        let body = bodyObject(request)
        #expect(body["model"] as? String == "m1")
        #expect(body["system"] as? String == "sys")
        let messages = try #require(body["messages"] as? [[String: Any]])
        let content = try #require(messages.first?["content"] as? [[String: Any]])
        #expect(content.first?["type"] as? String == "image")
        #expect(content.last?["text"] as? String == "hello")
    }

    @Test func anthropicKeyNeverAppearsInBody() async throws {
        let transport = FakeCloudHTTPTransport(json: #"{"content":[{"text":"ok"}]}"#)
        _ = try await AnthropicOneShotChatClient(apiKey: SecureString("secret-key-123"), transport: transport).send(sampleRequest)
        let bodyText = String(data: try #require(transport.lastRequest?.body), encoding: .utf8) ?? ""
        #expect(!bodyText.contains("secret-key-123"))
    }

    @Test func openAICompatibleBuildsRequestAndParsesReply() async throws {
        let transport = FakeCloudHTTPTransport(json: #"{"choices":[{"message":{"content":"answer"}}]}"#)
        let client = OpenAICompatibleOneShotChatClient(apiKey: SecureString("k"), baseURL: URL(string: "https://api.moonshot.ai")!, transport: transport)
        let reply = try await client.send(CloudChatRequest(systemPrompt: "sys", userPrompt: "q", modelName: "kimi", images: [pngBytes]))
        #expect(reply == "answer")
        let request = try #require(transport.lastRequest)
        #expect(request.url.absoluteString == "https://api.moonshot.ai/v1/chat/completions")
        #expect(request.credential?.headerName == "Authorization")
        #expect(request.credential?.valuePrefix == "Bearer ")
        #expect(revealedCredential(request) == "k")
        let messages = try #require(bodyObject(request)["messages"] as? [[String: Any]])
        let userContent = try #require(messages.last?["content"] as? [[String: Any]])
        let imageURL = (userContent.last?["image_url"] as? [String: Any])?["url"] as? String
        #expect(imageURL?.hasPrefix("data:image/png;base64,") == true)
    }

    @Test func geminiBuildsRequestAndParsesReply() async throws {
        let transport = FakeCloudHTTPTransport(json: #"{"candidates":[{"content":{"parts":[{"text":"g-reply"}]}}]}"#)
        let client = GeminiOneShotChatClient(apiKey: SecureString("gk"), transport: transport)
        let reply = try await client.send(CloudChatRequest(systemPrompt: "sys", userPrompt: "q", modelName: "gemini-2.5-flash", images: [pngBytes]))
        #expect(reply == "g-reply")
        let request = try #require(transport.lastRequest)
        #expect(request.url.path == "/v1beta/models/gemini-2.5-flash:generateContent")
        #expect(request.credential?.headerName == "x-goog-api-key")
        #expect(revealedCredential(request) == "gk")
        #expect(!request.url.absoluteString.contains("gk"))
        let contents = try #require(bodyObject(request)["contents"] as? [[String: Any]])
        let parts = try #require(contents.first?["parts"] as? [[String: Any]])
        #expect(parts.count == 2)
    }

    @Test func httpErrorSurfacesProviderMessage() async {
        let transport = FakeCloudHTTPTransport(json: #"{"error":{"message":"bad key"}}"#, statusCode: 401)
        let client = AnthropicOneShotChatClient(apiKey: SecureString("x"), transport: transport)
        await #expect(throws: CloudChatError.requestFailed(statusCode: 401, message: "bad key")) {
            _ = try await client.send(sampleRequest)
        }
    }

    @Test func unreadableRepliesThrow() async {
        let bad = FakeCloudHTTPTransport(json: "{}")
        await #expect(throws: CloudChatError.unreadableResponse) { _ = try await AnthropicOneShotChatClient(apiKey: SecureString("x"), transport: bad).send(sampleRequest) }
        await #expect(throws: CloudChatError.unreadableResponse) {
            _ = try await OpenAICompatibleOneShotChatClient(apiKey: SecureString("x"), baseURL: URL(string: "https://a.b")!, transport: bad).send(sampleRequest)
        }
        await #expect(throws: CloudChatError.unreadableResponse) { _ = try await GeminiOneShotChatClient(apiKey: SecureString("x"), transport: bad).send(sampleRequest) }
    }

    @Test func modelListingParsesEachProviderShape() async throws {
        let anthropic = try await AnthropicOneShotChatClient(apiKey: SecureString("x"), transport: FakeCloudHTTPTransport(json: #"{"data":[{"id":"a"},{"id":"b"}]}"#)).availableModelNames()
        #expect(anthropic == ["a", "b"])
        let openAI = try await OpenAICompatibleOneShotChatClient(apiKey: SecureString("x"), baseURL: URL(string: "https://a.b")!, transport: FakeCloudHTTPTransport(json: #"{"data":[{"id":"gpt"}]}"#)).availableModelNames()
        #expect(openAI == ["gpt"])
        let gemini = try await GeminiOneShotChatClient(apiKey: SecureString("x"), transport: FakeCloudHTTPTransport(json: #"{"models":[{"name":"models/gemini-2.5-flash"}]}"#)).availableModelNames()
        #expect(gemini == ["gemini-2.5-flash"])
    }

    @Test func mimeDetectionRecognisesCommonFormats() {
        #expect(CloudImageMIMEType.detect(Data([0xFF, 0xD8, 0xFF, 0xE0])) == "image/jpeg")
        #expect(CloudImageMIMEType.detect(Data([0x47, 0x49, 0x46, 0x38])) == "image/gif")
        #expect(CloudImageMIMEType.detect(Data("RIFF".utf8) + Data([0, 0, 0, 0]) + Data("WEBP".utf8)) == "image/webp")
        #expect(CloudImageMIMEType.detect(pngBytes) == "image/png")
    }

    @Test func errorMessageExtractionHandlesShapes() {
        #expect(CloudErrorMessage.extract(from: Data(#"{"error":"plain"}"#.utf8)) == "plain")
        #expect(CloudErrorMessage.extract(from: Data("not json".utf8)) == "not json")
    }

    @Test func factoryReturnsNilForLocalAndClientsForClouds() {
        #expect(CloudChatClientFactory.client(for: .local, apiKey: SecureString("x")) == nil)
        for service in ConnectorService.allCases where service.isCloud {
            #expect(CloudChatClientFactory.client(for: service, apiKey: SecureString("x")) != nil)
        }
    }

    @Test func panelMemberAndImageDescriberUseKeyAndReturnNilWithout() async {
        let transport = FakeCloudHTTPTransport(json: #"{"content":[{"text":"cloud answer"}]}"#)
        let member = CloudPanelMemberClient(service: .anthropic, modelName: "m", keys: FakeConnectorKeys(keys: [.anthropic: "k"]), transport: transport)
        #expect(await member.answer(question: "q", modelName: "ignored", language: .english) == "cloud answer")
        let keyless = CloudPanelMemberClient(service: .anthropic, modelName: "m", keys: FakeConnectorKeys(), transport: transport)
        #expect(await keyless.answer(question: "q", modelName: "ignored", language: .english) == nil)

        let describer = CloudImageDescriber(service: .anthropic, keys: FakeConnectorKeys(keys: [.anthropic: "k"]), transport: transport)
        #expect(await describer.describe(images: [pngBytes], question: "", modelName: "m", language: .english) == "cloud answer")
        let keylessDescriber = CloudImageDescriber(service: .anthropic, keys: FakeConnectorKeys(), transport: transport)
        #expect(await keylessDescriber.describe(images: [pngBytes], question: "", modelName: "m", language: .english) == nil)
    }
}
