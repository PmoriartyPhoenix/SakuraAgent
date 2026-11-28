import SwiftUI

/// Three dots that bounce one after another, shown while the assistant is
/// working but hasn't written anything yet. Holds still when Reduce Motion is on.
struct BouncingEllipsisView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let dotCount = 3
    private static let dotSize: CGFloat = 7
    private static let bounceHeight: CGFloat = 5
    /// One full bounce of a single dot, in seconds; each dot starts a third of a bounce after the last.
    private static let bounceDuration: Double = 0.9

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let elapsed = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<Self.dotCount, id: \.self) { index in
                    Circle()
                        .fill(.secondary)
                        .frame(width: Self.dotSize, height: Self.dotSize)
                        .offset(y: reduceMotion ? 0 : Self.verticalOffset(at: elapsed, dotIndex: index))
                }
            }
        }
        .padding(.vertical, 6)
        // A little in from the message text's left edge.
        .padding(.leading, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Thinking"))
    }

    /// How far above its resting place a dot sits: a sine arc for the first half of its
    /// cycle, resting for the second half, so the dots bounce in a wave.
    static func verticalOffset(at elapsed: TimeInterval, dotIndex: Int) -> CGFloat {
        let delay = Self.bounceDuration / Double(Self.dotCount) * Double(dotIndex)
        let phase = ((elapsed - delay).truncatingRemainder(dividingBy: Self.bounceDuration) + Self.bounceDuration)
            .truncatingRemainder(dividingBy: Self.bounceDuration) / Self.bounceDuration
        guard phase < 0.5 else { return 0 }
        return -Self.bounceHeight * CGFloat(sin(phase * 2 * .pi))
    }
}
