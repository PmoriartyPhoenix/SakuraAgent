import SwiftUI

/// The results table's relevance column: a horizontal bar gauge plus a
/// percent label, tinted from secondary (low) to accent (high).
struct RelevanceGaugeView: View {
    let relevance: Double

    private var clamped: Double { min(max(relevance, 0), 1) }

    var body: some View {
        HStack(spacing: 6) {
            Gauge(value: clamped, in: 0...1) {
                EmptyView()
            }
            .gaugeStyle(.linearCapacity)
            .tint(Gradient(colors: [.secondary, .accentColor]))
            .frame(width: 64)

            Text(clamped, format: .percent.precision(.fractionLength(0)))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Relevance"))
        .accessibilityValue(Text(clamped, format: .percent.precision(.fractionLength(0))))
    }
}
