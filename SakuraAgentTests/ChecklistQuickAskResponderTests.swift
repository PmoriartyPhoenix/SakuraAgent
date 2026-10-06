import Testing
@testable import SakuraAgent

struct ChecklistQuickAskResponderTests {
    private let step = WebsitePlanStep(id: "step-0", title: "Add your About page")

    @Test func validReplyIsReturnedAsIs() async {
        let client = FakeQuickAskInferenceClient(behavior: .reply("Click the plus button in the left sidebar."))
        let responder = ChecklistQuickAskResponder(client: client)

        let answer = await responder.answer(question: "I'm stuck", activeStep: step, language: .english)

        #expect(answer == "Click the plus button in the left sidebar.")
    }

    @Test func requestFailureFallsBackToAReadableMessage() async {
        let client = FakeQuickAskInferenceClient(behavior: .fail)
        let responder = ChecklistQuickAskResponder(client: client)

        let answer = await responder.answer(question: "I'm stuck", activeStep: step, language: .english)

        #expect(answer == ChecklistQuickAskResponder.fallbackAnswer(language: .english))
    }

    @Test func emptyReplyFallsBackToAReadableMessage() async {
        let client = FakeQuickAskInferenceClient(behavior: .reply("   "))
        let responder = ChecklistQuickAskResponder(client: client)

        let answer = await responder.answer(question: "I'm stuck", activeStep: step, language: .english)

        #expect(answer == ChecklistQuickAskResponder.fallbackAnswer(language: .english))
    }

    @Test func japaneseFallbackIsNotTheEnglishOne() {
        #expect(ChecklistQuickAskResponder.fallbackAnswer(language: .japanese) != ChecklistQuickAskResponder.fallbackAnswer(language: .english))
    }
}
