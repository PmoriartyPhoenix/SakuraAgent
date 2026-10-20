import Testing
@testable import SakuraAgent

struct MathExpressionExtractorTests {
    @Test func parsesAnArithmeticReply() async {
        let reply = #"""
        {"is_math": true, "kind": "arithmetic", "expression": "12*7+5", "variable": "", "latex": "12 \\times 7 + 5"}
        """#
        let extractor = MathExpressionExtractor(client: FakeMathExpressionExtractionInferenceClient(behavior: .reply(reply)))

        let result = await extractor.extract(problemText: "what's 12 times 7 plus 5?", language: .english)

        #expect(result?.isMath == true)
        #expect(result?.kind == .arithmetic)
        #expect(result?.expression == "12*7+5")
    }

    @Test func parsesAnEquationReplyWithAVariable() async {
        let reply = #"""
        {"is_math": true, "kind": "equation", "expression": "2*x + 3 = 11", "variable": "x", "latex": "2x + 3 = 11"}
        """#
        let extractor = MathExpressionExtractor(client: FakeMathExpressionExtractionInferenceClient(behavior: .reply(reply)))

        let result = await extractor.extract(problemText: "two x plus three equals eleven", language: .english)

        #expect(result?.kind == .equation)
        #expect(result?.variable == "x")
        #expect(result?.latex == "2x + 3 = 11")
    }

    @Test func parsesANonMathReply() async {
        let reply = #"""
        {"is_math": false, "kind": "none", "expression": "", "variable": "", "latex": ""}
        """#
        let extractor = MathExpressionExtractor(client: FakeMathExpressionExtractionInferenceClient(behavior: .reply(reply)))

        let result = await extractor.extract(problemText: "what's the capital of France?", language: .english)

        #expect(result?.isMath == false)
        #expect(result?.kind == .notMath)
    }

    @Test func returnsNilWhenTheClientFails() async {
        let extractor = MathExpressionExtractor(client: FakeMathExpressionExtractionInferenceClient(behavior: .fail))

        let result = await extractor.extract(problemText: "1+1", language: .english)

        #expect(result == nil)
    }

    @Test func returnsNilWhenTheReplyIsNotValidJSON() async {
        let extractor = MathExpressionExtractor(client: FakeMathExpressionExtractionInferenceClient(behavior: .reply("not json")))

        let result = await extractor.extract(problemText: "1+1", language: .english)

        #expect(result == nil)
    }

    @Test func unrecognizedKindFallsBackToNone() async {
        let reply = #"""
        {"is_math": true, "kind": "bogus", "expression": "x", "variable": "x", "latex": "x"}
        """#
        let extractor = MathExpressionExtractor(client: FakeMathExpressionExtractionInferenceClient(behavior: .reply(reply)))

        let result = await extractor.extract(problemText: "something", language: .english)

        #expect(result?.kind == .notMath)
    }
}
