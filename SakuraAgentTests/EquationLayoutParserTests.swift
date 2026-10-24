import CoreGraphics
import Testing
@testable import SakuraAgent

struct EquationLayoutParserTests {
    private func glyph(_ symbol: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> RecognizedGlyph {
        RecognizedGlyph(symbol: symbol, bounds: CGRect(x: x, y: y, width: width, height: height))
    }

    @Test func exponentFromARaisedSmallerGlyph() {
        let glyphs = [
            glyph("x", 0, 20, 20, 30),
            glyph("2", 22, 5, 10, 12),
        ]
        let tree = EquationLayoutParser.parse(glyphs)
        #expect(tree == .superscript(base: .literal("x"), exponent: .literal("2")))
    }

    @Test func fractionFromAWideBarWithContentAboveAndBelow() {
        let glyphs = [
            glyph("1", 10, 10, 20, 30),
            glyph("−", 0, 50, 60, 4),
            glyph("2", 10, 70, 20, 30),
        ]
        let tree = EquationLayoutParser.parse(glyphs)
        #expect(tree == .fraction(numerator: .literal("1"), denominator: .literal("2")))
    }

    /// A merely-wide minus with nothing stacked above and below it is not a
    /// fraction bar — it's an ordinary (if long) subtraction sign.
    @Test func wideMinusWithoutStackedContentStaysPlain() {
        let glyphs = [
            glyph("1", 0, 20, 20, 30),
            glyph("−", 24, 30, 60, 4),
            glyph("2", 90, 20, 20, 30),
        ]
        let tree = EquationLayoutParser.parse(glyphs)
        #expect(tree == .row([.literal("1"), .literal("−"), .literal("2")]))
    }

    @Test func radicalClaimsGlyphsToItsRight() {
        let glyphs = [
            glyph("√", 0, 10, 20, 40),
            glyph("x", 22, 15, 20, 30),
            glyph("+", 44, 20, 16, 20),
            glyph("1", 62, 15, 20, 30),
        ]
        let tree = EquationLayoutParser.parse(glyphs)
        #expect(tree == .radical(.row([.literal("x"), .literal("+"), .literal("1")])))
    }

    @Test func definiteIntegralWithUpperAndLowerBounds() {
        let glyphs = [
            glyph("∫", 0, 10, 20, 60),
            glyph("1", 22, 5, 10, 12),
            glyph("0", 22, 55, 10, 12),
            glyph("x", 35, 20, 20, 30),
            glyph("d", 58, 20, 12, 30),
            glyph("x", 72, 20, 14, 30),
        ]
        let tree = EquationLayoutParser.parse(glyphs)
        #expect(tree == .integral(
            kind: .single,
            lowerBound: .literal("0"),
            upperBound: .literal("1"),
            integrand: .row([.literal("x"), .literal("d"), .literal("x")])
        ))
    }

    @Test func longDivisionSplitsDivisorAndDividendAroundTheBracket() {
        let glyphs = [
            glyph("1", 0, 20, 16, 30),
            glyph("2", 18, 20, 16, 30),
            glyph("⟌", 36, 10, 30, 50),
            glyph("1", 68, 5, 16, 25),
            glyph("4", 86, 5, 16, 25),
            glyph("4", 104, 5, 16, 25),
        ]
        let tree = EquationLayoutParser.parse(glyphs)
        #expect(tree == .longDivision(
            divisor: .row([.literal("1"), .literal("2")]),
            dividend: .row([.literal("1"), .literal("4"), .literal("4")])
        ))
        #expect(EquationTextSerializer.displayText(tree) == "12⟌144")
    }

    @Test func keypadDerivativeAnchorClaimsEverythingToItsRight() {
        let glyphs = [
            glyph("d/dx", 0, 20, 40, 30),
            glyph("x", 44, 20, 20, 30),
            glyph("3", 66, 5, 10, 12),
        ]
        let tree = EquationLayoutParser.parse(glyphs)
        #expect(tree == .derivative(
            variable: "x",
            expression: .superscript(base: .literal("x"), exponent: .literal("3")),
            order: 1
        ))
    }

    @Test func plainConcatenationWithOperatorSpacing() {
        let glyphs = [
            glyph("3", 0, 20, 20, 30),
            glyph("+", 24, 20, 16, 20),
            glyph("4", 44, 20, 20, 30),
        ]
        let tree = EquationLayoutParser.parse(glyphs)
        #expect(EquationTextSerializer.displayText(tree) == "3 + 4")
    }

    @Test func singleGlyphParsesToABareLiteral() {
        #expect(EquationLayoutParser.parse([glyph("5", 0, 0, 20, 30)]) == .literal("5"))
    }

    @Test func emptyGlyphListParsesToEmpty() {
        #expect(EquationLayoutParser.parse([]) == .empty)
    }
}
