import Testing
import Foundation
@testable import SakuraAgent

/// One test shape for every thin `Ollama*InferenceClient`: each forwards its prompts to
/// `OllamaOneShotChatClient` with its own temperature and JSON schema. A stub `URLProtocol`
/// stands in for the server, so these check the exact request each client sends and that the
/// reply text comes back unchanged.
struct OllamaInferenceClientsTests {
    struct ClientCase: Sendable, CustomTestStringConvertible {
        let name: String
        let expectedTemperature: Double
        let sendsResponseSchema: Bool
        let call: @Sendable (OllamaOneShotChatClient) async throws -> String

        var testDescription: String { name }
    }

    static let cases: [ClientCase] = [
        ClientCase(name: "chat trigger rule suggestion", expectedTemperature: 0.3, sendsResponseSchema: true) {
            try await OllamaChatTriggerRuleSuggestionInferenceClient(chatClient: $0).suggest(systemPrompt: "system", userPrompt: "user", modelName: "model-x", numCtx: 777)
        },
        ClientCase(name: "text transform", expectedTemperature: 0, sendsResponseSchema: true) {
            try await OllamaTextTransformInferenceClient(chatClient: $0).transform(systemPrompt: "system", userPrompt: "user", modelName: "model-x", numCtx: 777)
        },
        ClientCase(name: "math expression extraction", expectedTemperature: 0, sendsResponseSchema: true) {
            try await OllamaMathExpressionExtractionInferenceClient(chatClient: $0).extract(systemPrompt: "system", userPrompt: "user", modelName: "model-x", numCtx: 777)
        },
        ClientCase(name: "stated answer extraction", expectedTemperature: 0, sendsResponseSchema: true) {
            try await OllamaStatedAnswerExtractionInferenceClient(chatClient: $0).extract(systemPrompt: "system", userPrompt: "user", modelName: "model-x", numCtx: 777)
        },
        ClientCase(name: "quick ask", expectedTemperature: 0.7, sendsResponseSchema: false) {
            try await OllamaQuickAskInferenceClient(chatClient: $0).answerQuestion(systemPrompt: "system", userPrompt: "user", modelName: "model-x", numCtx: 777)
        },
        ClientCase(name: "step guidance", expectedTemperature: 0.3, sendsResponseSchema: true) {
            try await OllamaStepGuidanceInferenceClient(chatClient: $0).generateGuidance(systemPrompt: "system", userPrompt: "user", modelName: "model-x", numCtx: 777)
        },
        ClientCase(name: "homework checker", expectedTemperature: 0, sendsResponseSchema: true) {
            try await OllamaHomeworkCheckerInferenceClient(chatClient: $0).checkAnswer(systemPrompt: "system", userPrompt: "user", modelName: "model-x", numCtx: 777)
        },
        ClientCase(name: "user preference consolidation", expectedTemperature: 0, sendsResponseSchema: true) {
            try await OllamaUserPreferenceConsolidationInferenceClient(chatClient: $0).consolidate(systemPrompt: "system", userPrompt: "user", modelName: "model-x", numCtx: 777)
        },
        ClientCase(name: "user preference extraction", expectedTemperature: 0, sendsResponseSchema: true) {
            try await OllamaUserPreferenceExtractionInferenceClient(chatClient: $0).extract(systemPrompt: "system", userPrompt: "user", modelName: "model-x", numCtx: 777)
        },
        ClientCase(name: "ensemble review", expectedTemperature: 0, sendsResponseSchema: true) {
            try await OllamaEnsembleReviewInferenceClient(chatClient: $0).review(systemPrompt: "system", userPrompt: "user", modelName: "model-x", numCtx: 777)
        },
        ClientCase(name: "prompt safety", expectedTemperature: 0, sendsResponseSchema: true) {
            try await OllamaPromptSafetyInferenceClient(chatClient: $0).check(systemPrompt: "system", userPrompt: "user", modelName: "model-x", numCtx: 777)
        },
        ClientCase(name: "keyword graph", expectedTemperature: 0.2, sendsResponseSchema: true) {
            try await OllamaKeywordGraphInferenceClient(chatClient: $0).generateGraph(systemPrompt: "system", userPrompt: "user", modelName: "model-x", numCtx: 777)
        }
    ]

    @Test(arguments: cases)
    func clientSendsItsPromptsAndReturnsTheReplyText(clientCase: ClientCase) async throws {
        let baseURL = StubOllamaURLProtocol.registerChatReply(content: "stub reply")
        let chatClient = OllamaOneShotChatClient(baseURL: baseURL, urlProtocolClasses: [StubOllamaURLProtocol.self])

        let reply = try await clientCase.call(chatClient)

        #expect(reply == "stub reply")
        let body = try #require(StubOllamaURLProtocol.requestBodies(for: baseURL).first)
        #expect(body["model"] as? String == "model-x")
        #expect(body["stream"] as? Bool == false)
        let options = try #require(body["options"] as? [String: Any])
        #expect(options["num_ctx"] as? Int == 777)
        #expect(options["temperature"] as? Double == clientCase.expectedTemperature)
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages.map { $0["role"] as? String } == ["system", "user"])
        #expect(messages.map { $0["content"] as? String } == ["system", "user"])
        #expect((body["format"] != nil) == clientCase.sendsResponseSchema)
    }

    @Test func aServerErrorSurfacesAsARequestFailure() async throws {
        let baseURL = StubOllamaURLProtocol.register(reply: .init(statusCode: 500, body: Data("{}".utf8)))
        let chatClient = OllamaOneShotChatClient(baseURL: baseURL, urlProtocolClasses: [StubOllamaURLProtocol.self])

        await #expect(throws: OllamaOneShotChatError.requestFailed) {
            _ = try await OllamaQuickAskInferenceClient(chatClient: chatClient).answerQuestion(systemPrompt: "s", userPrompt: "u", modelName: "m", numCtx: 1)
        }
    }

    @Test func imagesAreSentBase64EncodedOnTheUserMessage() async throws {
        let baseURL = StubOllamaURLProtocol.registerChatReply(content: "a cat")
        let chatClient = OllamaOneShotChatClient(baseURL: baseURL, urlProtocolClasses: [StubOllamaURLProtocol.self])
        let imageBytes = Data([1, 2, 3])

        _ = try await chatClient.send(systemPrompt: "s", userPrompt: "u", modelName: "m", numCtx: 1, temperature: 0, responseSchema: nil, userImages: [imageBytes])

        let body = try #require(StubOllamaURLProtocol.requestBodies(for: baseURL).first)
        let userMessage = try #require((body["messages"] as? [[String: Any]])?.last)
        #expect(userMessage["images"] as? [String] == [imageBytes.base64EncodedString()])
    }
}
