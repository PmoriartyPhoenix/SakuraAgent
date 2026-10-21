import Testing
@testable import SakuraAgent

struct MathNotationConverterTests {
    @Test func convertsLimitPhraseWithImplicitExponentAndCoefficient() {
        #expect(MathNotationConverter.convert("take the limit of f(x) x2 + 2x") == "lim f(x) x² + 2x")
    }

    @Test func convertsBareLimitOfPhrase() {
        #expect(MathNotationConverter.convert("limit of x2") == "lim x²")
    }

    @Test func convertsLimitTargetPhrase() {
        #expect(MathNotationConverter.convert("as x approaches 0") == "(x → 0)")
    }

    @Test func convertsSquaredAndCubedWords() {
        #expect(MathNotationConverter.convert("x squared") == "x²")
        #expect(MathNotationConverter.convert("x cubed") == "x³")
    }

    @Test func convertsWordOperators() {
        #expect(MathNotationConverter.convert("2 times 3") == "2 × 3")
        #expect(MathNotationConverter.convert("10 divided by 2") == "10 ÷ 2")
    }

    @Test func leavesCoefficientDigitBeforeLetterUnchanged() {
        #expect(MathNotationConverter.convert("2x") == "2x")
    }

    @Test func convertsExponentFusedDirectlyAgainstALeadingCoefficient() {
        #expect(MathNotationConverter.convert("2x2") == "2x²")
    }

    @Test func leavesLongerAlphanumericTokensUnchanged() {
        #expect(MathNotationConverter.convert("gpt4") == "gpt4")
        #expect(MathNotationConverter.convert("web3") == "web3")
    }

    @Test func combinesWithExistingBeautifierRules() {
        #expect(MathNotationConverter.convert("sqrt(x2)") == "√x²")
    }

    @Test func convertsLongDivisionPhraseWithoutTheWordBy() {
        #expect(MathNotationConverter.convert("2 divided 20040") == "2 ÷ 20040")
    }

    @Test func leavesUnrelatedDividedSentenceUnchanged() {
        #expect(MathNotationConverter.convert("the class was divided into groups") == "the class was divided into groups")
    }

    @Test func convertsIntegrationBoundsPhraseWithExponentsAndPreservesDerivativeNotation() {
        #expect(
            MathNotationConverter.convert("lim 0 to infinity of x3 + 2x2 + 5 dy/dx")
                == "lim 0 to infinity of x³ + 2x² + 5 dy/dx"
        )
    }

    @Test func leavesDerivativeNotationAloneOnItsOwn() {
        #expect(MathNotationConverter.convert("dy/dx") == "dy/dx")
        #expect(MathNotationConverter.convert("df/dx = 2x") == "df/dx = 2x")
    }

    @Test func protectsMultipleDerivativesInOneExpression() {
        #expect(MathNotationConverter.convert("dy/dx + dz/dx") == "dy/dx + dz/dx")
    }
}

struct MathNotationDetectorTests {
    @Test func detectsImplicitExponent() {
        #expect(MathNotationDetector.detects("x2 + 2x"))
    }

    @Test func detectsFunctionNotation() {
        #expect(MathNotationDetector.detects("f(x)"))
    }

    @Test func detectsLimitPhrase() {
        #expect(MathNotationDetector.detects("the limit of f(x)"))
    }

    @Test func detectsSquaredAndCubedWords() {
        #expect(MathNotationDetector.detects("x squared"))
        #expect(MathNotationDetector.detects("x cubed"))
    }

    @Test func detectsSqrtAndCaretExponent() {
        #expect(MathNotationDetector.detects("sqrt(144)"))
        #expect(MathNotationDetector.detects("x^2"))
    }

    @Test func doesNotDetectOrdinaryText() {
        #expect(!MathNotationDetector.detects("I have 2 cats and gpt4 is fast"))
        #expect(!MathNotationDetector.detects(""))
        #expect(!MathNotationDetector.detects("the class was divided into groups"))
    }

    @Test func detectsLongDivisionPhraseWithoutTheWordBy() {
        #expect(MathNotationDetector.detects("2 divided 20040"))
        #expect(MathNotationDetector.detects("10 divided by 2"))
    }

    @Test func detectsIntegrationBoundsPhraseWithImplicitExponents() {
        #expect(MathNotationDetector.detects("lim 0 to infinity of x3 + 2x2 + 5 dy/dx"))
    }

    @Test func detectsDerivativeNotation() {
        #expect(MathNotationDetector.detects("dy/dx"))
    }
}
