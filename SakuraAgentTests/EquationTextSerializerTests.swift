import Testing
@testable import SakuraAgent

struct EquationTextSerializerTests {
    @Test func exponent() {
        let node = EquationNode.superscript(base: .literal("x"), exponent: .literal("2"))
        #expect(EquationTextSerializer.displayText(node) == "x²")
        #expect(EquationTextSerializer.llmText(node) == "x^2")
        #expect(EquationTextSerializer.latex(node) == "{x}^{2}")
    }

    @Test func arithmeticOperatorsGetSpacedAndTranslated() {
        let node = EquationNode.row([.literal("3"), .literal("×"), .literal("4"), .literal("÷"), .literal("2")])
        #expect(EquationTextSerializer.displayText(node) == "3 × 4 ÷ 2")
        #expect(EquationTextSerializer.llmText(node) == "3 * 4 / 2")
    }

    @Test func fraction() {
        let node = EquationNode.fraction(
            numerator: .row([.literal("x"), .literal("+"), .literal("1")]),
            denominator: .literal("2")
        )
        #expect(EquationTextSerializer.displayText(node) == "(x + 1)/(2)")
        #expect(EquationTextSerializer.llmText(node) == "(x + 1)/(2)")
        #expect(EquationTextSerializer.latex(node) == "\\frac{x + 1}{2}")
    }

    @Test func radical() {
        let node = EquationNode.radical(.row([.literal("x"), .literal("+"), .literal("1")]))
        #expect(EquationTextSerializer.displayText(node) == "√(x + 1)")
        #expect(EquationTextSerializer.llmText(node) == "sqrt(x + 1)")
        #expect(EquationTextSerializer.latex(node) == "\\sqrt{x + 1}")
    }

    @Test func definiteIntegralWithDifferential() {
        let integrand = EquationNode.row([.superscript(base: .literal("x"), exponent: .literal("2")), .literal("d"), .literal("x")])
        let node = EquationNode.integral(kind: .single, lowerBound: .literal("0"), upperBound: .literal("1"), integrand: integrand)
        #expect(EquationTextSerializer.displayText(node) == "∫₀¹ x² dx")
        #expect(EquationTextSerializer.llmText(node) == "integral from 0 to 1 of x^2 dx")
    }

    @Test func indefiniteIntegral() {
        let node = EquationNode.integral(kind: .single, lowerBound: nil, upperBound: nil, integrand: .row([.literal("x"), .literal("d"), .literal("x")]))
        #expect(EquationTextSerializer.displayText(node) == "∫ x dx")
        #expect(EquationTextSerializer.llmText(node) == "integral of x dx")
    }

    @Test func doubleIntegral() {
        let node = EquationNode.integral(kind: .double, lowerBound: nil, upperBound: nil, integrand: .row([.literal("f"), .literal("d"), .literal("A")]))
        #expect(EquationTextSerializer.displayText(node) == "∬ f dA")
        #expect(EquationTextSerializer.llmText(node) == "double integral of f dA")
    }

    @Test func derivative() {
        let node = EquationNode.derivative(variable: "x", expression: .superscript(base: .literal("x"), exponent: .literal("3")), order: 1)
        #expect(EquationTextSerializer.displayText(node) == "d/dx x³")
        #expect(EquationTextSerializer.llmText(node) == "derivative with respect to x of x^3")
    }

    @Test func longDivision() {
        let node = EquationNode.longDivision(
            divisor: .row([.literal("1"), .literal("2")]),
            dividend: .row([.literal("1"), .literal("4"), .literal("4")])
        )
        #expect(EquationTextSerializer.displayText(node) == "12⟌144")
        #expect(EquationTextSerializer.llmText(node) == "long division: 144 / 12")
    }

    @Test func longDivisionWithAnXPlaceholderIsCalledOutExplicitly() {
        // One or more digits drawn/tapped as "X" (already a plain drawable
        // variable letter — see `MathSymbolTemplates`) means this is a
        // missing-digit puzzle, not an ordinary division problem: the LLM
        // form says so, rather than leaving a bare "1X4 / X2" to guess at.
        let node = EquationNode.longDivision(
            divisor: .row([.literal("x"), .literal("2")]),
            dividend: .row([.literal("1"), .literal("x"), .literal("4")])
        )
        let llmText = EquationTextSerializer.llmText(node)
        #expect(llmText.contains("digit"))
        #expect(llmText.contains("1x4") || llmText.contains("1X4"))
        #expect(llmText.contains("x2") || llmText.contains("X2"))
        #expect(EquationTextSerializer.displayText(node) == "x2⟌1x4")
    }

    @Test func constantsAndRelations() {
        #expect(EquationTextSerializer.llmText(.literal("π")) == "pi")
        #expect(EquationTextSerializer.llmText(.literal("∞")) == "infinity")
        #expect(EquationTextSerializer.llmText(.literal("≤")) == "<=")
        #expect(EquationTextSerializer.llmText(.literal("≥")) == ">=")
        #expect(EquationTextSerializer.llmText(.literal("≠")) == "!=")
        #expect(EquationTextSerializer.llmText(.literal("≈")) == "approximately equals")
        #expect(EquationTextSerializer.llmText(.literal("±")) == "+/-")
    }

    @Test func emptySlotRendersAsLatexSquare() {
        #expect(EquationTextSerializer.latex(.empty) == "\\square")
    }
}
