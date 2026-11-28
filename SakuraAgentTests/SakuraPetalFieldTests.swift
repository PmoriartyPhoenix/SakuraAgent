import Testing
import Foundation
import CoreGraphics
@testable import SakuraAgent

struct SakuraPetalFieldTests {
    private let canvasSize = CGSize(width: 800, height: 600)

    private func makeField(at date: Date) -> SakuraPetalField {
        var generator = SeededRandomNumberGenerator(seed: 7)
        var field = SakuraPetalField()
        field.releaseBlossoms(at: date, using: &generator)
        return field
    }

    @Test func eachCompletedStepReleasesTheSetNumberOfPetals() {
        let field = makeField(at: Date())
        #expect(field.petals.count == SakuraPetalField.petalsPerCompletedStep)
    }

    @Test func petalFallsDownwardAndDriftsRightOnTheBreeze() throws {
        let start = Date()
        let petal = try #require(makeField(at: start).petals.first)
        let early = try #require(petal.placement(at: start.addingTimeInterval(1), in: canvasSize))
        let late = try #require(petal.placement(at: start.addingTimeInterval(3), in: canvasSize))
        #expect(late.point.y > early.point.y)
        // Drift is far larger than the flutter amplitude, so the petal ends up farther right.
        #expect(late.point.x > early.point.x)
    }

    @Test func petalIsGoneBeforeItLetsGoAndAfterItLands() throws {
        let start = Date()
        let petal = try #require(makeField(at: start).petals.first)
        #expect(petal.placement(at: start.addingTimeInterval(-1), in: canvasSize) == nil)
        #expect(petal.placement(at: start.addingTimeInterval(60), in: canvasSize) == nil)
    }

    @Test func petalIsInvisibleAtTheMomentItLetsGo() throws {
        let start = Date()
        let petal = try #require(makeField(at: start).petals.first)
        let placement = try #require(petal.placement(at: start, in: canvasSize))
        #expect(placement.opacity == 0)
    }

    @Test func landedPetalsAreDroppedWhenNewOnesAreReleased() {
        let start = Date()
        var generator = SeededRandomNumberGenerator(seed: 7)
        var field = SakuraPetalField()
        field.releaseBlossoms(at: start, using: &generator)
        field.releaseBlossoms(at: start.addingTimeInterval(60), using: &generator)
        #expect(field.petals.count == SakuraPetalField.petalsPerCompletedStep)
    }

    @Test func petalSinksAtTwoAndAHalfCentimetersPerSecond() throws {
        let start = Date()
        let petal = try #require(makeField(at: start).petals.first)
        let first = try #require(petal.placement(at: start.addingTimeInterval(1), in: canvasSize))
        let second = try #require(petal.placement(at: start.addingTimeInterval(2), in: canvasSize))
        // 2.5 cm is about 70.9 points at 72 points per inch.
        #expect(abs((second.point.y - first.point.y) - 70.87) < 0.5)
    }

    @Test func petalsTakeDifferentPaths() throws {
        let start = Date()
        var generator = SeededRandomNumberGenerator(seed: 11)
        var field = SakuraPetalField()
        field.releaseBlossoms(at: start, using: &generator)
        // Compare how far each petal has moved sideways from where it started, a second in.
        let sidewaysShifts = try field.petals.map { petal -> Double in
            let placement = try #require(petal.placement(at: start.addingTimeInterval(2), in: canvasSize))
            return placement.point.x - petal.originXFraction * canvasSize.width
        }
        #expect(Set(sidewaysShifts.map { Int($0) }).count > 1)
    }

    @Test func seededGeneratorRepeats() {
        var first = SeededRandomNumberGenerator(seed: 1)
        var second = SeededRandomNumberGenerator(seed: 1)
        #expect(first.next() == second.next())
    }
}
