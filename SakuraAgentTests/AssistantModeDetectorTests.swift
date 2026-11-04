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

    /// Guards against the exact gap that let a short bare equation like
    /// "5x=10" silently inherit whatever mode was already active instead
    /// of ever reaching Homework Helper: this must route there even
    /// though the input is well under `shortInputCharacterThreshold`, and
    /// even though the client would throw if the classifier were ever
    /// actually called.
    @Test func bareEquationRoutesToHomeworkHelperWithoutClassifying() async {
        let client = FakeModeDetectionInferenceClient(behavior: .fail)
        let detector = AssistantModeDetector(client: client)

        for input in ["5x=10", "2+2=?", "3(x+2)=9", "x^2-4=0"] {
            let detected = await detector.detectMode(for: input, fallbackMode: .generalHelper)
            #expect(detected == .homeworkHelper, "\"\(input)\" should route to Homework Helper")
        }
    }

    /// Ordinary short input (greetings, acknowledgements) must keep
    /// falling back to the current mode exactly as before — the bare-
    /// equation check must not widen into a general "any short message"
    /// override.
    @Test func ordinaryShortInputIsUnaffectedByTheBareEquationCheck() async {
        let client = FakeModeDetectionInferenceClient(behavior: .fail)
        let detector = AssistantModeDetector(client: client)

        for input in ["hi", "ok thanks", "sure!"] {
            let detected = await detector.detectMode(for: input, fallbackMode: .generalHelper)
            #expect(detected == .generalHelper, "\"\(input)\" should keep falling back, not be reclassified")
        }
    }

    @Test func systemPromptMentionsEveryMode() {
        #expect(AssistantModeDetector.systemPrompt.contains("websiteHelper"))
        #expect(AssistantModeDetector.systemPrompt.contains("homeworkHelper"))
        #expect(AssistantModeDetector.systemPrompt.contains("generalHelper"))
    }
}
