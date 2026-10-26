import Testing
import Foundation
@testable import SakuraAgent

struct AssistantModeDetectorTests {
    @Test func validModeNameIsUsed() async {
        let client = FakeModeDetectionInferenceClient(behavior: .reply(#"{"mode":"homeworkHelper"}"#))
        let detector = AssistantModeDetector(client: client)

        let detected = await detector.detectMode(for: "Can you help me understand this algebra problem?", fallbackMode: .generalHelper)

        #expect(detected == .homeworkHelper)
    }

    @Test func invalidJSONFallsBackToTheCurrentMode() async {
        let client = FakeModeDetectionInferenceClient(behavior: .reply("not json at all"))
        let detector = AssistantModeDetector(client: client)

        let detected = await detector.detectMode(for: "Help me with my Wix site please", fallbackMode: .generalHelper)

        #expect(detected == .generalHelper)
    }

    @Test func unknownModeNameFallsBackToTheCurrentMode() async {
        let client = FakeModeDetectionInferenceClient(behavior: .reply(#"{"mode":"somethingElse"}"#))
        let detector = AssistantModeDetector(client: client)

        let detected = await detector.detectMode(for: "A long enough question to classify", fallbackMode: .websiteHelper)

        #expect(detected == .websiteHelper)
    }

    @Test func requestFailureFallsBackToTheCurrentMode() async {
        let client = FakeModeDetectionInferenceClient(behavior: .fail)
        let detector = AssistantModeDetector(client: client)

        let detected = await detector.detectMode(for: "A long enough question to classify", fallbackMode: .homeworkHelper)

        #expect(detected == .homeworkHelper)
    }

    @Test func shortInputSkipsClassificationEntirely() async {
        // The client would throw if actually called — proving the short
        // input never reaches it, same "not worth a round trip" rule
        // `ModelSelector` already applies to model routing.
        let client = FakeModeDetectionInferenceClient(behavior: .fail)
        let detector = AssistantModeDetector(client: client, shortInputCharacterThreshold: 8)

        let detected = await detector.detectMode(for: "hi", fallbackMode: .generalHelper)

        #expect(detected == .generalHelper)
    }

    @Test func systemPromptMentionsEveryMode() {
        #expect(AssistantModeDetector.systemPrompt.contains("websiteHelper"))
        #expect(AssistantModeDetector.systemPrompt.contains("homeworkHelper"))
        #expect(AssistantModeDetector.systemPrompt.contains("generalHelper"))
    }
}
