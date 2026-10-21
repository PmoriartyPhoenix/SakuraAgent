import Testing
@testable import SakuraAgent

struct KyoikuKanjiValidatorTests {
    private func grades(_ counts: [Int: Int]) -> [Int: String] {
        counts.reduce(into: [Int: String]()) { result, entry in
            result[entry.key] = String(repeating: "漢", count: entry.value)
        }
    }

    private let exactOfficialCounts: [Int: Int] = [1: 80, 2: 160, 3: 200, 4: 200, 5: 185, 6: 181]

    @Test func theExactOfficialCountsAreAccepted() {
        let result = grades(exactOfficialCounts)
        #expect(KyoikuKanjiValidator.isPlausible(result))
    }

    @Test func missingAnyGradeIsRejected() {
        var counts = exactOfficialCounts
        counts[6] = nil
        let result = grades(counts)
        #expect(!KyoikuKanjiValidator.isPlausible(result))
    }

    @Test func emptyStringForAGradeIsRejected() {
        var result = grades(exactOfficialCounts)
        result[6] = ""
        #expect(!KyoikuKanjiValidator.isPlausible(result))
    }

    @Test func aSmallDeviationWithinTheToleranceIsAccepted() {
        // Grade 1 off by exactly the ±3 tolerance in each direction.
        var low = exactOfficialCounts
        low[1] = 77
        var high = exactOfficialCounts
        high[1] = 83
        #expect(KyoikuKanjiValidator.isPlausible(grades(low)))
        #expect(KyoikuKanjiValidator.isPlausible(grades(high)))
    }

    @Test func aDeviationBeyondThePerGradeToleranceIsRejected() {
        var tooLow = exactOfficialCounts
        tooLow[1] = 76
        var tooHigh = exactOfficialCounts
        tooHigh[1] = 84
        #expect(!KyoikuKanjiValidator.isPlausible(grades(tooLow)))
        #expect(!KyoikuKanjiValidator.isPlausible(grades(tooHigh)))
    }

    @Test func everyGradeIndividuallyInToleranceButTotalTooFarOffIsRejected() {
        // Each grade's deviation is within its own ±3 tolerance, but all
        // six nudged the same direction pushes the total outside its own
        // ±10 tolerance (1006 + 6*3 = 1024).
        let counts = exactOfficialCounts.mapValues { $0 + 3 }
        #expect(!KyoikuKanjiValidator.isPlausible(grades(counts)))
    }

    @Test func totalWithinToleranceIsAccepted() {
        var counts = exactOfficialCounts
        counts[6] = exactOfficialCounts[6]! + 3 // total 1006 + 3, within ±10
        #expect(KyoikuKanjiValidator.isPlausible(grades(counts)))
    }
}
