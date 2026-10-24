import CoreGraphics
import Testing
@testable import SakuraAgent

/// Exercises `PointCloudRecognizer` against the real production templates
/// (`MathSymbolTemplates.all`) using independently hand-authored stroke
/// input — not the library's own private template points — so these tests
/// catch a real recognition regression rather than just confirming the
/// recognizer can match its own data back to itself.
struct PointCloudRecognizerTests {
    private func line(_ a: CGPoint, _ b: CGPoint, steps: Int = 10) -> [CGPoint] {
        (0...steps).map { i in
            let t = CGFloat(i) / CGFloat(steps)
            return CGPoint(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y))
        }
    }

    private func topCandidates(_ strokes: [[CGPoint]]) -> [PointCloudRecognizer.Candidate] {
        PointCloudRecognizer.recognize(strokes: strokes, templates: MathSymbolTemplates.all)
    }

    @Test func recognizesAPlusSign() {
        let strokes = [
            line(CGPoint(x: 50, y: 10), CGPoint(x: 50, y: 90)),
            line(CGPoint(x: 10, y: 50), CGPoint(x: 90, y: 50)),
        ]
        #expect(topCandidates(strokes).first?.symbol == "+")
    }

    @Test func recognitionIsInvariantToScaleAndTranslation() {
        let base = [
            line(CGPoint(x: 50, y: 10), CGPoint(x: 50, y: 90)),
            line(CGPoint(x: 10, y: 50), CGPoint(x: 90, y: 50)),
        ]
        let movedAndScaled = base.map { stroke in
            stroke.map { CGPoint(x: $0.x * 4 + 800, y: $0.y * 4 + 300) }
        }
        #expect(topCandidates(movedAndScaled).first?.symbol == "+")
    }

    @Test func recognitionIsInvariantToWhichStrokeIsDrawnFirst() {
        let barStrokes = [
            line(CGPoint(x: 14, y: 35), CGPoint(x: 86, y: 35)),
            line(CGPoint(x: 14, y: 65), CGPoint(x: 86, y: 65)),
        ]
        #expect(topCandidates(barStrokes).first?.symbol == "=")
        #expect(topCandidates(barStrokes.reversed()).first?.symbol == "=")
    }

    @Test func recognitionToleratesSmallJitter() {
        let base = [
            line(CGPoint(x: 18, y: 15), CGPoint(x: 82, y: 85)),
            line(CGPoint(x: 82, y: 15), CGPoint(x: 18, y: 85)),
        ]
        let jittered = base.map { stroke in
            stroke.map { CGPoint(x: $0.x + CGFloat.random(in: -2...2), y: $0.y + CGFloat.random(in: -2...2)) }
        }
        #expect(topCandidates(jittered).first?.symbol == "×")
    }

    @Test func disambiguatesTwoVisuallyDistinctCrossedShapes() {
        let plus = [
            line(CGPoint(x: 50, y: 14), CGPoint(x: 50, y: 86)),
            line(CGPoint(x: 14, y: 50), CGPoint(x: 86, y: 50)),
        ]
        let times = [
            line(CGPoint(x: 14, y: 14), CGPoint(x: 86, y: 86)),
            line(CGPoint(x: 86, y: 14), CGPoint(x: 14, y: 86)),
        ]
        #expect(topCandidates(plus).first?.symbol == "+")
        #expect(topCandidates(times).first?.symbol == "×")
    }

    /// A hand-drawn long-division bracket (a tall left curve plus a top
    /// bar) should rank above an ordinary closing parenthesis, even though
    /// both have a similar curve.
    @Test func longDivisionBracketOutranksAPlainParenthesis() {
        let bracket = [
            (0...20).map { i -> CGPoint in
                let t = CGFloat(i) / 20
                let angle = (-65 + t * 130) * CGFloat.pi / 180
                return CGPoint(x: 18 + 40 * cos(angle), y: 52 + 40 * sin(angle))
            },
            line(CGPoint(x: 18, y: 10), CGPoint(x: 92, y: 10)),
        ]
        #expect(topCandidates(bracket).first?.symbol == "⟌")
    }

    @Test func noStrokesProducesNoCandidates() {
        #expect(topCandidates([]).isEmpty)
    }

    /// A single tap/dot with no real path isn't a recognizable gesture.
    @Test func aDegenerateSingleStrokeProducesNoCandidates() {
        #expect(topCandidates([[CGPoint(x: 10, y: 10)]]).isEmpty)
    }
}
