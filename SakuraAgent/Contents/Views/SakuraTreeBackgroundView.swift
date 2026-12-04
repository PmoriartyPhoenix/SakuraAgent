import SwiftUI

/// The splash backdrop: a painted cherry tree (trunk on the left, canopy along the
/// top, open pink sky below) with the falling petals drawn over it. The painting
/// is static; the petals the splash drops as each check completes are the only
/// animation.
struct SakuraTreeBackgroundView: View {
    let petalField: SakuraPetalField

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // Filled to the window and cropped at the edges; its ratio is nearly the window's.
            Image("SplashBackground")
                .resizable()
                .scaledToFill()
            TimelineView(.animation(paused: reduceMotion || petalField.petals.isEmpty)) { context in
                Canvas { graphics, size in
                    if !reduceMotion {
                        drawFallingPetals(in: &graphics, size: size, at: context.date)
                    }
                }
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }

    /// Each falling blossom as a notched petal that rolls over as it tumbles.
    private func drawFallingPetals(in graphics: inout GraphicsContext, size: CGSize, at date: Date) {
        for petal in petalField.petals {
            guard let placement = petal.placement(at: date, in: size) else { continue }
            var petalContext = graphics
            petalContext.translateBy(x: placement.point.x, y: placement.point.y)
            petalContext.rotate(by: .radians(placement.rotation))
            // Turning edge-on and back gives the tumble; it never fully vanishes.
            petalContext.scaleBy(x: 1, y: max(abs(cos(placement.rotation * 1.7)), 0.25))
            petalContext.opacity = placement.opacity
            let shape = SakuraShapes.petal.applying(CGAffineTransform(scaleX: petal.size, y: petal.size))
            petalContext.fill(
                shape,
                with: .linearGradient(
                    Gradient(colors: [Color.white, Color(red: 1.0, green: 0.74, blue: 0.83)]),
                    startPoint: CGPoint(x: 0, y: -petal.size / 2),
                    endPoint: CGPoint(x: 0, y: petal.size / 2)
                )
            )
            petalContext.stroke(shape, with: .color(Color(red: 0.95, green: 0.6, blue: 0.72).opacity(0.6)), lineWidth: 0.5)
        }
    }
}

/// The two reusable outlines, drawn at unit size and scaled where used.
private enum SakuraShapes {
    /// One notched petal about one unit tall, tip at the top, base at the bottom.
    static let petal: Path = {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 0.5))
        path.addCurve(to: CGPoint(x: -0.5, y: -0.15), control1: CGPoint(x: -0.25, y: 0.4), control2: CGPoint(x: -0.55, y: 0.2))
        path.addCurve(to: CGPoint(x: -0.12, y: -0.5), control1: CGPoint(x: -0.45, y: -0.45), control2: CGPoint(x: -0.25, y: -0.55))
        // The small notch at the tip that marks a cherry petal.
        path.addLine(to: CGPoint(x: 0, y: -0.38))
        path.addLine(to: CGPoint(x: 0.12, y: -0.5))
        path.addCurve(to: CGPoint(x: 0.5, y: -0.15), control1: CGPoint(x: 0.25, y: -0.55), control2: CGPoint(x: 0.45, y: -0.45))
        path.addCurve(to: CGPoint(x: 0, y: 0.5), control1: CGPoint(x: 0.55, y: 0.2), control2: CGPoint(x: 0.25, y: 0.4))
        path.closeSubpath()
        return path
    }()
}

/// A repeatable random source, so the canopy is drawn identically each launch.
/// `nonisolated` because it is plain value-type math, also used off the main actor (the petal field and its tests);
/// the project defaults types to the main actor, which would make the `RandomNumberGenerator` conformance main-actor-only.
nonisolated struct SeededRandomNumberGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    /// SplitMix64: small, fast, and good enough for scenery.
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58476D1CE4E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D049BB133111EB
        return mixed ^ (mixed >> 31)
    }
}
