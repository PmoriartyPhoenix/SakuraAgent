import CoreGraphics
import Testing
@testable import SakuraAgent

@MainActor
struct EquationInputCoordinatorTests {
    /// The pause-commit timer races the test's own execution the same way
    /// `VoiceInputCoordinator`'s unstructured recognition `Task` does — poll
    /// instead of guessing a fixed delay (same fix as `VoiceInputCoordinatorTests`).
    private func waitUntil(timeoutMilliseconds: Int = 2000, _ condition: () -> Bool) async {
        let attempts = timeoutMilliseconds / 5
        for _ in 0..<attempts {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    private func line(_ a: CGPoint, _ b: CGPoint, steps: Int = 10) -> [CGPoint] {
        (0...steps).map { i in
            let t = CGFloat(i) / CGFloat(steps)
            return CGPoint(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y))
        }
    }

    private func drawPlusSign(into coordinator: EquationInputCoordinator) {
        coordinator.beginStroke(at: CGPoint(x: 50, y: 10))
        for point in line(CGPoint(x: 50, y: 10), CGPoint(x: 50, y: 90)).dropFirst() {
            coordinator.extendCurrentStroke(to: point)
        }
        coordinator.endStroke()
        coordinator.beginStroke(at: CGPoint(x: 10, y: 50))
        for point in line(CGPoint(x: 10, y: 50), CGPoint(x: 90, y: 50)).dropFirst() {
            coordinator.extendCurrentStroke(to: point)
        }
        coordinator.endStroke()
        coordinator.commitNow()
    }

    @Test func drawingASingleStrokeSymbolCommitsOnSpace() {
        // A pure vertical line with no flag is genuinely closer to `!`'s
        // template than to `1`'s (see `MathSymbolTemplates`'s own
        // disambiguation note) — drawing the flag too is both the more
        // realistic input and the one that isn't ambiguous between the two.
        let coordinator = EquationInputCoordinator()
        coordinator.beginStroke(at: CGPoint(x: 38, y: 22))
        for point in line(CGPoint(x: 38, y: 22), CGPoint(x: 50, y: 10)).dropFirst() {
            coordinator.extendCurrentStroke(to: point)
        }
        for point in line(CGPoint(x: 50, y: 10), CGPoint(x: 50, y: 90)).dropFirst() {
            coordinator.extendCurrentStroke(to: point)
        }
        coordinator.endStroke()
        coordinator.commitNow()

        #expect(coordinator.glyphs.count == 1)
        #expect(coordinator.glyphs.first?.symbol == "1")
    }

    @Test func multipleStrokesDrawnBeforeCommitBelongToOneSymbol() {
        let coordinator = EquationInputCoordinator()
        drawPlusSign(into: coordinator)

        #expect(coordinator.glyphs.count == 1)
        #expect(coordinator.glyphs.first?.symbol == "+")
    }

    @Test func pauseAfterAStrokeCommitsWithoutAnExplicitCommand() async {
        let coordinator = EquationInputCoordinator()
        coordinator.beginStroke(at: CGPoint(x: 50, y: 10))
        for point in line(CGPoint(x: 50, y: 10), CGPoint(x: 50, y: 90)).dropFirst() {
            coordinator.extendCurrentStroke(to: point)
        }
        coordinator.endStroke()

        await waitUntil { !coordinator.glyphs.isEmpty }
        #expect(coordinator.glyphs.count == 1)
    }

    @Test func undoRemovesTheLastGlyphAndItsInk() {
        let coordinator = EquationInputCoordinator()
        coordinator.insertLiteral("3")
        coordinator.insertLiteral("+")
        coordinator.insertLiteral("4")
        #expect(coordinator.glyphs.count == 3)

        coordinator.undoLastSymbol()
        #expect(coordinator.glyphs.map(\.symbol) == ["3", "+"])
        #expect(coordinator.inkStrokeGroups.count == 2)
    }

    @Test func selectCandidateSwapsTheLastGlyphWithoutChangingItsPosition() {
        let coordinator = EquationInputCoordinator()
        coordinator.insertLiteral("5")
        let originalBounds = coordinator.glyphs[0].bounds

        coordinator.selectCandidate("6")

        #expect(coordinator.glyphs[0].symbol == "6")
        #expect(coordinator.glyphs[0].bounds == originalBounds)
    }

    @Test func clearResetsEverything() {
        let coordinator = EquationInputCoordinator()
        coordinator.insertLiteral("1")
        coordinator.insertFractionTemplate()
        coordinator.insertLiteral("2")

        coordinator.clear()

        #expect(coordinator.glyphs.isEmpty)
        #expect(coordinator.inkStrokeGroups.isEmpty)
        #expect(coordinator.liveLatex == "\\square")
        #expect(!coordinator.canInsert)
    }

    /// Tapping the fraction key, drawing into the numerator, advancing, then
    /// drawing into the denominator should land both in the same equation
    /// the way a fully hand-drawn fraction would — proving keypad and
    /// drawn input share one active slot.
    @Test func fractionKeyThenDrawnDigitsProduceAFraction() {
        let coordinator = EquationInputCoordinator()
        coordinator.insertFractionTemplate()
        drawDigitOne(into: coordinator)
        coordinator.advanceToNextSlot()
        drawDigitTwo(into: coordinator)

        #expect(coordinator.liveDisplayText == "(1)/(2)")
        #expect(coordinator.liveLLMText == "(1)/(2)")
        #expect(coordinator.canInsert)
    }

    // Scaled down from `MathSymbolTemplates`' own digit shapes (same
    // proportions, a quarter the size) — a realistically compact gesture for
    // a numerator/denominator slot, rather than a full-canvas-sized digit
    // that would physically overflow the tight gap on either side of the bar.
    private func drawDigitOne(into coordinator: EquationInputCoordinator) {
        coordinator.beginStroke(at: CGPoint(x: 9.5, y: 5.5))
        for point in line(CGPoint(x: 9.5, y: 5.5), CGPoint(x: 12.5, y: 2.5)).dropFirst() {
            coordinator.extendCurrentStroke(to: point)
        }
        for point in line(CGPoint(x: 12.5, y: 2.5), CGPoint(x: 12.5, y: 22.5)).dropFirst() {
            coordinator.extendCurrentStroke(to: point)
        }
        coordinator.endStroke()
        coordinator.commitNow()
    }

    private func drawDigitTwo(into coordinator: EquationInputCoordinator) {
        let points = [
            CGPoint(x: 6.25, y: 6.25), CGPoint(x: 8.75, y: 2.5), CGPoint(x: 16.25, y: 2.5), CGPoint(x: 18.75, y: 6.25),
            CGPoint(x: 17, y: 10.5), CGPoint(x: 6.25, y: 21.25), CGPoint(x: 20, y: 21.25),
        ]
        coordinator.beginStroke(at: points[0])
        for i in 0..<(points.count - 1) {
            for point in line(points[i], points[i + 1]).dropFirst() {
                coordinator.extendCurrentStroke(to: point)
            }
        }
        coordinator.endStroke()
        coordinator.commitNow()
    }

    @Test func insertCallsBackWithLLMTextAndClosesThePad() {
        let coordinator = EquationInputCoordinator()
        coordinator.isPadOpen = true
        coordinator.insertLiteral("5")
        var inserted: String?
        coordinator.onInsertText = { inserted = $0 }

        coordinator.insert()

        #expect(inserted == "5")
        #expect(coordinator.lastInsertedText == "5")
        #expect(coordinator.glyphs.isEmpty)
        #expect(!coordinator.isPadOpen)
    }

    @Test func insertDoesNothingWhileAStructuralSlotIsStillEmpty() {
        let coordinator = EquationInputCoordinator()
        coordinator.insertFractionTemplate()
        var insertedAnything = false
        coordinator.onInsertText = { _ in insertedAnything = true }

        coordinator.insert()

        #expect(!insertedAnything)
        #expect(!coordinator.glyphs.isEmpty) // nothing was cleared
    }

    @Test func longDivisionExposesPartsForTheDedicatedPreviewView() {
        let coordinator = EquationInputCoordinator()
        coordinator.insertLiteral("1")
        coordinator.insertLiteral("2")
        coordinator.insertLongDivisionTemplate()
        coordinator.insertLiteral("1")
        coordinator.insertLiteral("4")
        coordinator.insertLiteral("4")

        #expect(coordinator.longDivisionParts?.divisor == "12")
        #expect(coordinator.longDivisionParts?.dividend == "144")
        #expect(coordinator.liveLLMText == "long division: 144 / 12")
    }
}
