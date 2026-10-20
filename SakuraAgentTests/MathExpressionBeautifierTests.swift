import Testing
@testable import SakuraAgent

struct MathExpressionBeautifierTests {
    @Test func replacesMultiplicationAndDivisionSigns() {
        #expect(MathExpressionBeautifier.beautify("12*7") == "12×7")
        #expect(MathExpressionBeautifier.beautify("12/7") == "12÷7")
    }

    @Test func replacesSingleTokenSquareRootWithoutParens() {
        #expect(MathExpressionBeautifier.beautify("sqrt(144)") == "√144")
    }

    @Test func replacesMultiTokenSquareRootKeepingParens() {
        #expect(MathExpressionBeautifier.beautify("sqrt(x+1)") == "√(x+1)")
    }

    @Test func replacesSimpleIntegerExponentsWithSuperscripts() {
        #expect(MathExpressionBeautifier.beautify("x^2") == "x²")
        #expect(MathExpressionBeautifier.beautify("2^10") == "2¹⁰")
    }

    @Test func leavesNonNumericExponentsUnchanged() {
        #expect(MathExpressionBeautifier.beautify("x^(n+1)") == "x^(n+1)")
    }

    @Test func combinesMultipleReplacementsInOneExpression() {
        #expect(MathExpressionBeautifier.beautify("2*x^2 + sqrt(4)") == "2×x² + √4")
    }
}
