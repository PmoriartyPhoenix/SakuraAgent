import Foundation
import Testing
@testable import SakuraAgent

struct PlainMathLatexTests {
    @Test func exponentsAndOperatorsAreTypeset() {
        #expect(PlainMathLatex.latex(from: "x**2 - 4 = 0") == "x^{2} - 4 = 0")
        #expect(PlainMathLatex.latex(from: "x² − 4") == "x^{2} - 4")
    }

    @Test func fractionsRootsAndPiAreTypeset() {
        #expect(PlainMathLatex.latex(from: "(1)/(2)") == "\\frac{1}{2}")
        #expect(PlainMathLatex.latex(from: "sqrt(x) + pi*r^2") == "\\sqrt{x} + \\pi \\cdot r^{2}")
    }
}

struct GeometryFigureRecognizerTests {
    @Test func pythagoreanWithLettersLabelsTheAreas() {
        let figure = GeometryFigureRecognizer.recognize("a^2 + b^2 = c^2")
        guard case .pythagorean(_, _, let hypotenuse, let areaA, _, let areaC, _, _)? = figure else {
            Issue.record("expected a Pythagorean figure, got \(String(describing: figure))")
            return
        }
        #expect(hypotenuse == "c")
        #expect(areaA == "a²")
        #expect(areaC == "c²")
    }

    @Test func pythagoreanWithNumbersComputesTheAreas() {
        let figure = GeometryFigureRecognizer.recognize("3² + 4² = 5²")
        guard case .pythagorean(_, _, _, let areaA, let areaB, let areaC, _, _)? = figure else {
            Issue.record("expected a Pythagorean figure, got \(String(describing: figure))")
            return
        }
        #expect([areaA, areaB, areaC] == ["9", "16", "25"])
    }

    @Test func circleFormulasAreRecognized() {
        #expect(GeometryFigureRecognizer.recognize("C = πd") == .circle(.circumferenceFromDiameter, letter: "d"))
        #expect(GeometryFigureRecognizer.recognize("C = 2πr") == .circle(.circumferenceFromRadius, letter: "r"))
        #expect(GeometryFigureRecognizer.recognize("A = πr²") == .circle(.area, letter: "r"))
        #expect(GeometryFigureRecognizer.recognize("A = pi * r^2") == .circle(.area, letter: "r"))
    }

    @Test func flatShapeAreaFormulasAreRecognized() {
        #expect(GeometryFigureRecognizer.recognize("A = lw") == .rectangle(width: "l", height: "w"))
        #expect(GeometryFigureRecognizer.recognize("A = 1/2 b h") == .triangle(base: "b", height: "h"))
        #expect(GeometryFigureRecognizer.recognize("A = s^2") == .square(side: "s"))
    }

    @Test func ordinaryAlgebraIsNotAShape() {
        #expect(GeometryFigureRecognizer.recognize("x = ab") == nil)
        #expect(GeometryFigureRecognizer.recognize("2x + 3 = 11") == nil)
    }
}

struct StandardEquationDetectorTests {
    @Test func aFunctionOfXIsFoundAndGraphed() {
        let problem = StandardEquationDetector.detect(in: "plot y = x^2 - 4")
        #expect(problem?.plainText == "y = x^2 - 4")
        #expect(problem?.plotsAutomatically == true)
    }

    @Test func aFormulaInsideASentenceIsFound() {
        let problem = StandardEquationDetector.detect(in: "Explain a^2 + b^2 = c^2 please")
        #expect(problem?.plainText == "a^2 + b^2 = c^2")
        #expect(problem?.figure != nil)
    }

    @Test func theTheoremByNameGetsTheGenericPicture() {
        let problem = StandardEquationDetector.detect(in: "Tell me about the Pythagorean theorem")
        #expect(problem?.figure == GeometryFigureRecognizer.genericPythagorean)
    }

    @Test func ordinaryHomeworkIsLeftAlone() {
        #expect(StandardEquationDetector.detect(in: "solve 2x + 3 = 11") == nil)
        #expect(StandardEquationDetector.detect(in: "hello there") == nil)
    }
}

struct PadMathRequestTests {
    private func request(_ operation: PadOperation, _ text: String, limitPoint: String = "0", range: ClosedRange<Double> = -10...10) -> SolverRequest? {
        if case .success(let request) = PadMathRequest.build(operation, text: text, limitPoint: limitPoint, plotRange: range) {
            return request
        }
        return nil
    }

    @Test func solveReadsAnEquationInItsLetter() {
        #expect(request(.solve, "x^2 - 4 = 0") == SolverRequest(kind: "equation", expression: "x^2 - 4 = 0", variable: "x"))
    }

    @Test func solvingAFunctionFindsWhereItCrossesZero() {
        #expect(request(.solve, "y = x^2 - 4") == SolverRequest(kind: "equation", expression: "x^2 - 4 = 0", variable: "x"))
    }

    @Test func aSumWithNoLettersIsArithmetic() {
        #expect(request(.solve, "2 + 3 =") == SolverRequest(kind: "arithmetic", expression: "2 + 3", variable: ""))
    }

    @Test func solveNeedsAnEqualsWhenThereIsALetter() {
        #expect(PadMathRequest.build(.solve, text: "2x") == .failure(.needsEquals))
        #expect(PadMathRequest.build(.solve, text: "  ") == .failure(.nothingWritten))
    }

    @Test func graphUsesTheRightSideAndTheRange() {
        #expect(request(.graph, "y = x^2 - 4", range: -5...5) == SolverRequest(kind: "plot", expression: "x^2 - 4", variable: "x,-5.0,5.0"))
    }

    @Test func calculusButtonsPickTheVariable() {
        #expect(request(.derivative, "x^3") == SolverRequest(kind: "derivative", expression: "x^3", variable: "x"))
        #expect(request(.limit, "sin(x)/x", limitPoint: "0") == SolverRequest(kind: "limit", expression: "sin(x)/x", variable: "x->0"))
    }

    @Test func algebraButtonsTakeAnExpression() {
        #expect(request(.expand, "(x+1)(y+3)") == SolverRequest(kind: "expand", expression: "(x+1)(y+3)", variable: ""))
        #expect(PadMathRequest.build(.factor, text: "x = 4") == .failure(.expectsExpression))
    }

    @Test func onlyTheGraphIsAllowedWithoutGivingAnAnswer() {
        #expect(PadOperation.allCases.filter { !$0.givesAnAnswer } == [.graph])
    }
}
