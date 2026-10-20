import Testing
import Foundation
@testable import SakuraAgent

struct OllamaChatManagerTests {
    // MARK: - Intent parsing

    @Test func parseIntentRecognizesEachValidWord() {
        #expect(OllamaChatManager.parseIntent(from: "CODING") == .coding)
        #expect(OllamaChatManager.parseIntent(from: "GENERAL") == .general)
        #expect(OllamaChatManager.parseIntent(from: "CREATIVE") == .creative)
    }

    @Test func parseIntentIsCaseInsensitive() {
        #expect(OllamaChatManager.parseIntent(from: "coding") == .coding)
        #expect(OllamaChatManager.parseIntent(from: "Creative") == .creative)
    }

    @Test func parseIntentTrimsSurroundingWhitespace() {
        #expect(OllamaChatManager.parseIntent(from: "  GENERAL \n") == .general)
    }

    @Test func parseIntentFallsBackToGeneralForGarbageReply() {
        #expect(OllamaChatManager.parseIntent(from: "I think this is a coding question!") == .general)
        #expect(OllamaChatManager.parseIntent(from: "") == .general)
    }

    // MARK: - Request building: exact keep_alive values per step

    @Test func routingStepRequestUsesZeroKeepAlive() {
        let request = OllamaChatManager.buildRequest(
            baseURL: URL(string: "http://localhost:11434")!,
            modelName: "llama3.2:1b",
            systemPrompt: "classify",
            userPrompt: "hello",
            keepAlive: .seconds(0),
            stream: false
        )
        let body = try! JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        #expect(body["keep_alive"] as? Int == 0)
        #expect(body["model"] as? String == "llama3.2:1b")
        #expect(body["stream"] as? Bool == false)
    }

    @Test func answerStepRequestUsesFiveMinuteKeepAlive() {
        let request = OllamaChatManager.buildRequest(
            baseURL: URL(string: "http://localhost:11434")!,
            modelName: "qwen3:8b",
            systemPrompt: nil,
            userPrompt: "hello",
            keepAlive: .duration("5m"),
            stream: false
        )
        let body = try! JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        #expect(body["keep_alive"] as? String == "5m")
    }

    // MARK: - End-to-end routing table lookup

    @Test func respondRoutesCodingIntentToTheCodingModel() async throws {
        let transport = FakeOllamaHTTPTransport(dataBehaviors: [
            .respond(data: chatResponseJSON(content: "CODING"), statusCode: 200),
            .respond(data: chatResponseJSON(content: "here's your code"), statusCode: 200),
        ])
        let manager = OllamaChatManager(
            transport: transport,
            routingTable: [.coding: "qwen2.5-coder:7b", .general: "qwen3:8b", .creative: "qwen3:8b"]
        )

        let reply = try await manager.respond(to: "write me a function")

        #expect(reply == "here's your code")
        let secondRequestBody = try! JSONSerialization.jsonObject(with: transport.capturedRequests[1].httpBody!) as! [String: Any]
        #expect(secondRequestBody["model"] as? String == "qwen2.5-coder:7b")
    }

    @Test func respondFallsBackToTheFallbackModelWhenRoutingFails() async throws {
        let transport = FakeOllamaHTTPTransport(dataBehaviors: [
            .fail,
            .respond(data: chatResponseJSON(content: "a general answer"), statusCode: 200),
        ])
        let manager = OllamaChatManager(transport: transport, fallbackAnswerModelName: "qwen3:8b")

        let reply = try await manager.respond(to: "anything")

        #expect(reply == "a general answer")
        let secondRequestBody = try! JSONSerialization.jsonObject(with: transport.capturedRequests[1].httpBody!) as! [String: Any]
        #expect(secondRequestBody["model"] as? String == "qwen3:8b")
    }

    @Test func respondFallsBackWhenRouterReturnsAnUnrecognizedWord() async throws {
        let transport = FakeOllamaHTTPTransport(dataBehaviors: [
            .respond(data: chatResponseJSON(content: "WHO_KNOWS"), statusCode: 200),
            .respond(data: chatResponseJSON(content: "fallback answer"), statusCode: 200),
        ])
        let manager = OllamaChatManager(
            transport: transport,
            routingTable: [.general: "qwen3:8b"],
            fallbackAnswerModelName: "qwen3:8b"
        )

        let reply = try await manager.respond(to: "anything")

        #expect(reply == "fallback answer")
    }

    @Test func respondThrowsATypedErrorWhenTheAnswerStepFails() async {
        let transport = FakeOllamaHTTPTransport(dataBehaviors: [
            .respond(data: chatResponseJSON(content: "GENERAL"), statusCode: 200),
            .fail,
        ])
        let manager = OllamaChatManager(transport: transport)

        await #expect(throws: OllamaChatManagerError.requestFailed) {
            try await manager.respond(to: "anything")
        }
    }

    @Test func respondThrowsDecodingFailedForUndecodableAnswerJSON() async {
        let transport = FakeOllamaHTTPTransport(dataBehaviors: [
            .respond(data: chatResponseJSON(content: "GENERAL"), statusCode: 200),
            .respond(data: Data("not json".utf8), statusCode: 200),
        ])
        let manager = OllamaChatManager(transport: transport)

        await #expect(throws: OllamaChatManagerError.decodingFailed) {
            try await manager.respond(to: "anything")
        }
    }

    // MARK: - Streaming

    @Test func streamResponseYieldsIncrementalContentFromMultipleChunks() async throws {
        let chunks: [Data] = [
            streamChunkJSON(content: "Hello", done: false),
            streamChunkJSON(content: " there", done: false),
            streamChunkJSON(content: "", done: true),
        ]
        let transport = FakeOllamaHTTPTransport(
            dataBehaviors: [.respond(data: chatResponseJSON(content: "GENERAL"), statusCode: 200)],
            streamLines: chunks
        )
        let manager = OllamaChatManager(transport: transport)

        var collected = ""
        let stream = await manager.streamResponse(to: "hello")
        for try await piece in stream {
            collected += piece
        }

        #expect(collected == "Hello there")
    }

    @Test func streamResponsePropagatesAFailedStream() async {
        let transport = FakeOllamaHTTPTransport(
            dataBehaviors: [.respond(data: chatResponseJSON(content: "GENERAL"), statusCode: 200)],
            streamShouldFail: true
        )
        let manager = OllamaChatManager(transport: transport)

        let stream = await manager.streamResponse(to: "hello")
        await #expect(throws: OllamaChatManagerError.requestFailed) {
            for try await _ in stream {}
        }
    }

    // MARK: - Fixtures

    private func chatResponseJSON(content: String) -> Data {
        let object: [String: Any] = ["message": ["role": "assistant", "content": content]]
        return try! JSONSerialization.data(withJSONObject: object)
    }

    private func streamChunkJSON(content: String, done: Bool) -> Data {
        let object: [String: Any] = ["message": ["role": "assistant", "content": content], "done": done]
        return try! JSONSerialization.data(withJSONObject: object)
    }
}
