import Testing
@testable import SakuraAgent

struct EnsembleQuestionPlannerTests {
    private func plan(_ question: String, hasImage: Bool = false) -> EnsembleQuestionPlan {
        EnsembleQuestionPlanner.plan(for: question, hasImage: hasImage)
    }

    @Test(arguments: ["hello", "Thanks!", "こんにちは。", "What's up?"])
    func smallTalkRunsNoAgents(question: String) {
        #expect(plan(question) == .noAgents)
    }

    @Test(arguments: ["how are you?", "How are you?!", "how do you feel", "How do you feel?", "are you working", "status", "元気ですか？"])
    func statusQuestionsGetTheStatusAgentOnly(question: String) {
        let result = plan(question)
        #expect(result.followUp == .status)
        #expect(result.runsAgents)
        #expect(!result.runsWebSearch)
        #expect(!result.runsMathCheck)
        #expect(result.maximumModelMembers == 0)
    }

    @Test func aLearnedStatusPhraseGetsTheStatusAgent() {
        let learned = EnsembleQuestionPlanner.plan(for: "You alive?", hasImage: false, keywordRules: [rule("you alive", .status)])
        #expect(learned.followUp == .status)
    }

    @Test func aStatusPhraseInsideARealQuestionIsNotAStatusCheck() {
        #expect(plan("how do you feel about the French Revolution").followUp == nil)
    }

    @Test func aGreetingWithARealQuestionStillRunsAgents() {
        #expect(plan("hello, what's the weather in Ann Arbor today?").runsAgents)
    }

    @Test func aPlainQuestionGetsTheFullPanelAndTheWebAgent() {
        let result = plan("what is the capital of France")
        #expect(result.runsAgents)
        #expect(result.runsWebSearch)
        #expect(!result.runsMathCheck)
        #expect(result.maximumModelMembers == nil)
    }

    @Test(arguments: ["what's the latest news on the election", "weather in Tokyo", "今日のニュース"])
    func freshFactsReachTheWeb(question: String) {
        let result = plan(question)
        #expect(result.runsWebSearch)
        #expect(result.maximumModelMembers == nil)
    }

    @Test(arguments: ["who plays Gandalf in the Lord of the Rings", "tell me about Ian McKellen", "what movies is Ian McKellen in", "Tolkien was born where"])
    func questionsAboutPeopleAndFilmsReachTheWebWithAFullPanel(question: String) {
        let result = plan(question)
        #expect(result.runsWebSearch)
        #expect(result.maximumModelMembers == nil)
    }

    @Test func anOrdinaryQuestionGetsTheWebAgent() {
        #expect(plan("how do I make toast").runsWebSearch)
        #expect(plan("Can I use a pencil").runsWebSearch)
    }

    @Test(arguments: ["solve x^2 - 4 = 0", "what is 12 * 7"])
    func aMathQuestionTheSolverSettlesSkipsTheWeb(question: String) {
        #expect(!plan(question).runsWebSearch)
    }

    @Test(arguments: ["solve x^2 - 4 = 0", "what is 12 * 7", "微分してください"])
    func mathLookingQuestionsRunTheMathCheck(question: String) {
        #expect(plan(question).runsMathCheck)
    }

    @Test func complexQuestionsKeepTheFullPanel() {
        let result = plan("explain how photosynthesis works")
        #expect(result.runsWebSearch)
        #expect(result.maximumModelMembers == nil)
    }

    @Test func explainAfterAMathQuestionUsesTheMathStepsAgent() {
        let result = EnsembleQuestionPlanner.plan(for: "explain", hasImage: false, previousQuestion: "solve x^2 - 4 = 0", previousReply: "x = 2 or x = -2")
        #expect(result.followUp == .explainMath)
        #expect(result.runsMathCheck)
        #expect(!result.runsWebSearch)
    }

    @Test func explainAfterAMathAnswerUsesTheMathStepsAgent() {
        let result = EnsembleQuestionPlanner.plan(for: "show the steps", hasImage: false, previousQuestion: "what's the root?", previousReply: "x^2 = 4, so x = 2")
        #expect(result.followUp == .explainMath)
    }

    @Test func explainAfterANonMathTurnIsNotAMathFollowUp() {
        let result = EnsembleQuestionPlanner.plan(for: "explain", hasImage: false, previousQuestion: "tell me about Kyoto", previousReply: "Kyoto is a city in Japan with many temples.")
        #expect(result.followUp == nil)
    }

    @Test func explainAfterAKanjiLookupTeachesTheLookupMethod() {
        let result = EnsembleQuestionPlanner.plan(for: "explain", hasImage: false, previousQuestion: "漢", previousReply: nil)
        #expect(result.followUp == .kanjiLookupMethod)
    }

    @Test func askingHowToLookUpAKanjiTeachesTheLookupMethod() {
        #expect(EnsembleQuestionPlanner.plan(for: "how do I look up 憂 by radical?", hasImage: false).followUp == .kanjiLookupMethod)
        #expect(EnsembleQuestionPlanner.plan(for: "この漢字の部首は？", hasImage: false).followUp == .kanjiLookupMethod)
    }

    @Test func aJapaneseQuestionWithWhyIsNotAKanjiFollowUp() {
        #expect(EnsembleQuestionPlanner.plan(for: "なぜ空は青いの", hasImage: false).followUp == nil)
    }

    @Test func aLongMessageThatSaysExplainIsAFreshQuestion() {
        let long = "explain in detail how the Treaty of Versailles influenced the political situation in Europe during the nineteen thirties"
        #expect(EnsembleQuestionPlanner.plan(for: long, hasImage: false, previousQuestion: "2+2", previousReply: "4").followUp == nil)
    }

    private func rule(_ keyword: String, _ classification: EnsembleKeywordClassification) -> EnsembleKeywordRule {
        EnsembleKeywordRule(keyword: keyword, classification: classification)
    }

    @Test func aLearnedFreshFactsKeywordReachesTheWeb() {
        let question = "what is the GDP of Japan"
        #expect(plan(question).maximumModelMembers == nil)
        let learned = EnsembleQuestionPlanner.plan(for: question, hasImage: false, keywordRules: [rule("gdp", .freshFacts)])
        #expect(learned.runsWebSearch)
        #expect(learned.maximumModelMembers == nil)
    }

    @Test func aLearnedMathKeywordRunsTheMathCheck() {
        let learned = EnsembleQuestionPlanner.plan(for: "what is the gcd of those", hasImage: false, keywordRules: [rule("gcd", .math)])
        #expect(learned.runsMathCheck)
    }

    @Test func aLearnedComplexKeywordKeepsTheFullPanel() {
        let learned = EnsembleQuestionPlanner.plan(for: "give me a haiku about rain", hasImage: false, keywordRules: [rule("haiku", .complex)])
        #expect(learned.maximumModelMembers == nil)
        #expect(learned.runsWebSearch)
    }

    @Test func aLearnedSmallTalkPhraseRunsNoAgents() {
        let learned = EnsembleQuestionPlanner.plan(for: "Yo, what's good?!", hasImage: false, keywordRules: [rule("yo what's good", .smallTalk)])
        #expect(learned == .noAgents)
    }

    @Test func aSmallTalkPhraseInsideARealQuestionIsNotSmallTalk() {
        let learned = EnsembleQuestionPlanner.plan(for: "yo what's good for dinner near me", hasImage: false, keywordRules: [rule("yo", .smallTalk)])
        #expect(learned.runsAgents)
    }

    @Test func anAttachedImageAlwaysGetsEveryAgent() {
        #expect(plan("hi", hasImage: true) == .everyAgent)
    }
}
