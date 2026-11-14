import Testing
import CoreGraphics
@testable import SakuraAgent

struct HomeworkScanCandidateMergerTests {
    private func line(_ text: String, y: Double = 0.1) -> RecognizedPageLine {
        RecognizedPageLine(text: text, normalizedBounds: CGRect(x: 0.1, y: y, width: 0.5, height: 0.05))
    }

    @Test func agreeingModelAndOCRProduceAConfidentCandidateWithAHighlightBox() {
        let result = HomeworkScanCandidateMerger.merge(
            modelEquations: [ReadEquation(problemNumber: "1", latex: "2x+3=11", expression: "2*x + 3 = 11")],
            ocrLines: [line("2x + 3 = 11")]
        )
        #expect(result.count == 1)
        #expect(result[0].needsReview == false)
        #expect(result[0].sourceRect != nil)
        #expect(result[0].problemNumber == "1")
    }

    @Test func disagreementFlagsTheCandidateForReview() {
        let result = HomeworkScanCandidateMerger.merge(
            modelEquations: [ReadEquation(problemNumber: nil, latex: "", expression: "7*y - 4 = 24")],
            ocrLines: [line("Name: Hana Date: Tuesday")]
        )
        #expect(result[0].needsReview)
        #expect(result[0].sourceRect == nil)
    }

    @Test func noOCRTextMeansNothingCrossChecksTheModel() {
        let result = HomeworkScanCandidateMerger.merge(
            modelEquations: [ReadEquation(problemNumber: nil, latex: "", expression: "x + 1 = 2")],
            ocrLines: []
        )
        #expect(result[0].needsReview)
    }

    @Test func withoutAModelReadingOnlyMathLookingOCRLinesSurviveAndAreAllFlagged() {
        let result = HomeworkScanCandidateMerger.merge(
            modelEquations: nil,
            ocrLines: [line("Homework 3"), line("3x - 5 = 10", y: 0.3), line("Name: Hana", y: 0.5)]
        )
        #expect(result.count == 1)
        #expect(result[0].needsReview)
        #expect(result[0].plainText.contains("3x") || result[0].plainText.contains("3*x"))
    }

    @Test func lookAlikeOperatorsCompareEqual() {
        #expect(HomeworkScanCandidateMerger.similarity("2 × 3", "2*3") == 1.0)
        #expect(HomeworkScanCandidateMerger.similarity("abc", "xyz") == 0)
        #expect(HomeworkScanCandidateMerger.similarity("", "x") == 0)
    }
}

struct HomeworkScanInsertFormatterTests {
    @Test func includedEquationsAreNumberedAndExcludedOnesSkipped() {
        let text = HomeworkScanInsertFormatter.format([
            ScannedEquationCandidate(plainText: "2*x + 3 = 11", needsReview: false),
            ScannedEquationCandidate(plainText: "skip me", needsReview: false, isIncluded: false),
            ScannedEquationCandidate(plainText: "x^2 = 9", needsReview: true),
        ])
        #expect(text == "1) 2*x + 3 = 11\n2) x^2 = 9")
    }

    @Test func printedProblemNumbersAreKept() {
        let text = HomeworkScanInsertFormatter.format([ScannedEquationCandidate(problemNumber: "3a", plainText: "y = 2", needsReview: false)])
        #expect(text == "3a) y = 2")
    }

    @Test func emptyOrBlankCandidatesProduceNothing() {
        #expect(HomeworkScanInsertFormatter.format([ScannedEquationCandidate(plainText: "   ", needsReview: false)]).isEmpty)
    }
}
