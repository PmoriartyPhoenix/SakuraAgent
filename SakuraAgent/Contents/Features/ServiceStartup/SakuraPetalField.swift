import Foundation
import CoreGraphics

/// One falling blossom on the splash screen. Positions are fractions of the
/// background's size so the same petal works at any window size.
struct SakuraPetal: Identifiable, Equatable {
    /// How fast blossoms sink: 2.5 cm per second, at 72 points per inch (half the speed they first had).
    static let fallSpeedPointsPerSecond: Double = 2.5 / 2.54 * 72
    /// Longest a petal is kept, far beyond any window's fall time, so landed ones get dropped.
    static let maximumLifetime: TimeInterval = 30

    let id = UUID()
    let bornAt: Date
    /// Where under the canopy it lets go: 0 = left edge, 1 = right edge.
    let originXFraction: Double
    /// Where it lets go vertically: 0 = top edge (the canopy's lower edge sits near the top).
    let originYFraction: Double
    /// How far the breeze carries it to the right, as a fraction of width.
    let windDriftFraction: Double
    /// Side-to-side flutter: how wide, how many swings during the fall, and where in the swing it starts.
    let swayAmplitudeFraction: Double
    let swayCycles: Double
    let swayPhase: Double
    /// A second, slower wander layered on the flutter so no two petals trace the same path.
    let wanderAmplitudeFraction: Double
    let wanderCycles: Double
    let wanderPhase: Double
    /// Petal length in points and how fast it tumbles (radians per second).
    let size: Double
    let spinRate: Double

    /// Where the petal is, drawn how, at `date`.
    /// `nil` before it lets go and once it has finished falling.
    func placement(at date: Date, in canvasSize: CGSize) -> SakuraPetalPlacement? {
        let elapsed = date.timeIntervalSince(bornAt)
        guard elapsed >= 0 else { return nil }
        let startY = originYFraction * canvasSize.height
        // Constant fall speed, so a taller window means a longer fall.
        let fallDuration = (canvasSize.height - startY) / Self.fallSpeedPointsPerSecond
        guard fallDuration > 0 else { return nil }
        let progress = elapsed / fallDuration
        guard progress < 1 else { return nil }

        let fallY = startY + progress * (canvasSize.height - startY)
        // A light breeze from the left: steady drift to the right plus a gentle flutter.
        let driftX = progress * windDriftFraction * canvasSize.width
        let swayX = sin(progress * 2 * .pi * swayCycles + swayPhase) * swayAmplitudeFraction * canvasSize.width
        let wanderX = sin(progress * 2 * .pi * wanderCycles + wanderPhase) * wanderAmplitudeFraction * canvasSize.width
        let positionX = originXFraction * canvasSize.width + driftX + swayX + wanderX

        // Fade in as it leaves the branch and out as it reaches the ground.
        let fadeIn = min(progress / 0.08, 1)
        let fadeOut = min((1 - progress) / 0.15, 1)
        return SakuraPetalPlacement(
            point: CGPoint(x: positionX, y: fallY),
            rotation: swayPhase + elapsed * spinRate,
            opacity: min(fadeIn, fadeOut)
        )
    }
}

/// Where a petal is drawn at one moment.
struct SakuraPetalPlacement: Equatable {
    let point: CGPoint
    /// Radians.
    let rotation: Double
    let opacity: Double
}

/// The blossoms currently in the air. Each completed splash step lets a few
/// go from the canopy.
struct SakuraPetalField {
    static let petalsPerCompletedStep = 8

    private(set) var petals: [SakuraPetal] = []

    /// Releases blossoms for one completed step and forgets any that have already landed.
    mutating func releaseBlossoms<Generator: RandomNumberGenerator>(
        at date: Date,
        using generator: inout Generator
    ) {
        petals.removeAll { $0.bornAt.addingTimeInterval(SakuraPetal.maximumLifetime) <= date }
        for _ in 0..<Self.petalsPerCompletedStep {
            petals.append(
                SakuraPetal(
                    bornAt: date,
                    // They let go along the painted canopy, which spans the top; the range starts right of the trunk.
                    originXFraction: Double.random(in: 0.15...0.92, using: &generator),
                    originYFraction: Double.random(in: 0.02...0.1, using: &generator),
                    // Each petal gets its own random path: some ride the breeze far, some
                    // barely drift, and each flutters and wanders differently on the way down.
                    windDriftFraction: Double.random(in: 0.03...0.3, using: &generator),
                    swayAmplitudeFraction: Double.random(in: 0.01...0.04, using: &generator),
                    swayCycles: Double.random(in: 1...4, using: &generator),
                    swayPhase: Double.random(in: 0...(2 * .pi), using: &generator),
                    wanderAmplitudeFraction: Double.random(in: 0.005...0.05, using: &generator),
                    wanderCycles: Double.random(in: 0.3...1.2, using: &generator),
                    wanderPhase: Double.random(in: 0...(2 * .pi), using: &generator),
                    size: Double.random(in: 9...15, using: &generator),
                    spinRate: Double.random(in: -1.2...1.2, using: &generator)
                )
            )
        }
    }

    /// Convenience using the system random source.
    mutating func releaseBlossoms(at date: Date) {
        var generator = SystemRandomNumberGenerator()
        releaseBlossoms(at: date, using: &generator)
    }
}
