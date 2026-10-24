import ManifoldKit
import Testing
@testable import SakuraAgent

struct EquationTextPrettifierTests {
    // MARK: - Round trip against the serializer's own grammar

    @Test func roundTripsEveryLLMTextPhraseBackToItsDisplayForm() {
        let cases: [EquationNode] = [
            .superscript(base: .literal("x"), exponent: .literal("2")),
            .fraction(numerator: .row([.literal("x"), .literal("+"), .literal("1")]), denominator: .literal("2")),
            .radical(.row([.literal("x"), .literal("+"), .literal("1")])),
            .integral(kind: .single, lowerBound: .literal("0"), upperBound: .literal("1"), integrand: .row([
                .superscript(base: .literal("x"), exponent: .literal("2")), .literal("d"), .literal("x"),
            ])),
            .integral(kind: .double, lowerBound: nil, upperBound: nil, integrand: .row([.literal("f"), .literal("d"), .literal("A")])),
            .derivative(variable: "x", expression: .superscript(base: .literal("x"), exponent: .literal("3")), order: 1),
            .longDivision(divisor: .row([.literal("1"), .literal("2")]), dividend: .row([.literal("1"), .literal("4"), .literal("4")])),
        ]
        for node in cases {
            let llm = EquationTextSerializer.llmText(node)
            let expectedDisplay = EquationTextSerializer.displayText(node)
            #expect(EquationTextPrettifier.prettify(llm, role: .user) == expectedDisplay, "round trip failed for \(llm)")
        }
    }

    @Test func plainOperatorWordsConvertForUserMessages() {
        #expect(EquationTextPrettifier.prettify("pi", role: .user) == "π")
        #expect(EquationTextPrettifier.prettify("infinity", role: .user) == "∞")
        #expect(EquationTextPrettifier.prettify("x <= 4", role: .user) == "x ≤ 4")
        #expect(EquationTextPrettifier.prettify("x^2", role: .user) == "x²")
        #expect(EquationTextPrettifier.prettify("sqrt(16)", role: .user) == "√16")
    }

    // MARK: - LaTeX from assistant replies

    @Test func convertsDollarDelimitedDefiniteIntegral() {
        let result = EquationTextPrettifier.prettify("The answer is $\\int_0^1 x^2\\,dx$ which simplifies.", role: .assistant)
        #expect(result == "The answer is ∫₀¹ x² dx which simplifies.")
    }

    @Test func convertsFraction() {
        #expect(EquationTextPrettifier.prettify("Take \\(\\frac{1}{2}\\) of it.", role: .assistant) == "Take (1)/(2) of it.")
    }

    @Test func convertsSquareRoot() {
        #expect(EquationTextPrettifier.prettify("$\\sqrt{x}$ is the answer.", role: .assistant) == "√(x) is the answer.")
    }

    @Test func convertsCommonLatexSymbols() {
        #expect(EquationTextPrettifier.prettify("$a \\times b \\leq \\pi$", role: .assistant) == "a × b ≤ π")
    }

    // MARK: - Things that must never be touched

    @Test func leavesFencedCodeBlocksUntouched() {
        let text = "Use this:\n```\nlet x = 1^2\n```\nDone."
        #expect(EquationTextPrettifier.prettify(text, role: .assistant) == text)
    }

    @Test func leavesInlineCodeUntouched() {
        let text = "Call `sqrt(x)` here."
        #expect(EquationTextPrettifier.prettify(text, role: .assistant) == text)
    }

    @Test func leavesURLsUntouched() {
        let text = "See https://example.com/x^2/divided/by/3 for more."
        #expect(EquationTextPrettifier.prettify(text, role: .assistant) == text)
    }

    @Test func leavesOrdinaryProseSlashesUntouched() {
        #expect(EquationTextPrettifier.prettify("and/or", role: .assistant) == "and/or")
        #expect(EquationTextPrettifier.prettify("the date is 10/24/2026", role: .assistant) == "the date is 10/24/2026")
    }

    @Test func leavesUnclosedLatexUntouchedMidStream() {
        let streaming = "The answer is $\\frac{1"
        #expect(EquationTextPrettifier.prettify(streaming, role: .assistant) == streaming)
    }

    @Test func wordPhraseMathIsNotAppliedToAssistantProse() {
        // "divided" without MathNotationDetector's digit requirement should
        // never fire for either role, but word-operator phrases like
        // "x squared" are user-input-only — this checks the role gate itself.
        let text = "x squared is a common phrase in this explanation."
        #expect(EquationTextPrettifier.prettify(text, role: .assistant) == text)
    }
}
