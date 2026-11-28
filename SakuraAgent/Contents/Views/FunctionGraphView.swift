import Charts
import SwiftUI

/// The Equation Pad's graph: a function sampled by the math solver, drawn as
/// a line with the axes through zero. Gaps (where the function is undefined,
/// like 1/x at 0) break the line instead of joining across them.
struct FunctionGraphView: View {
    let plot: FunctionPlot

    var body: some View {
        Chart {
            RuleMark(x: .value("x", 0)).foregroundStyle(.secondary.opacity(0.5))
            RuleMark(y: .value("y", 0)).foregroundStyle(.secondary.opacity(0.5))
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                ForEach(Array(segment.enumerated()), id: \.offset) { _, point in
                    LineMark(x: .value("x", point.x), y: .value("y", point.y), series: .value("part", index))
                        .foregroundStyle(Color.accentColor)
                        .interpolationMethod(.linear)
                }
            }
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: yDomain)
        .chartXAxisLabel("x", alignment: .trailing)
        .chartYAxisLabel("y", position: .top, alignment: .leading)
        .clipped()
        .accessibilityLabel(String(localized: "Graph of \(plot.title)"))
    }

    // MARK: - Data

    private struct Point {
        let x: Double
        let y: Double
    }

    /// Runs of consecutive defined points; an undefined point ends a run.
    private var segments: [[Point]] {
        var result: [[Point]] = []
        var current: [Point] = []
        for sample in plot.points {
            if let y = sample.y {
                current.append(Point(x: sample.x, y: y))
            } else if !current.isEmpty {
                result.append(current)
                current = []
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private var xDomain: ClosedRange<Double> {
        let xs = plot.points.map(\.x)
        guard let low = xs.min(), let high = xs.max(), low < high else { return -10...10 }
        return low...high
    }

    /// Fits the curve, but never lets a steep one (1/x near 0) squash the rest:
    /// the view is capped to a window around the middle of the values.
    private var yDomain: ClosedRange<Double> {
        let ys = plot.points.compactMap(\.y).sorted()
        guard let first = ys.first, let last = ys.last else { return -10...10 }
        var low = first
        var high = last
        if ys.count > 10 {
            let trimmed = ys[(ys.count / 20)..<(ys.count - ys.count / 20)]
            let spread = (trimmed.last ?? last) - (trimmed.first ?? first)
            low = max(first, (trimmed.first ?? first) - spread)
            high = min(last, (trimmed.last ?? last) + spread)
        }
        if high - low < 1e-6 { return (low - 1)...(high + 1) }
        let padding = (high - low) * 0.08
        return (low - padding)...(high + padding)
    }
}
