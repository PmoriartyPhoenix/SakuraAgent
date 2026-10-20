import SwiftUI

/// Draws the long-division bracket notation (a horizontal bar over the
/// dividend with a corner bracket on its left, the divisor sitting outside
/// to the left) — a layout convention no Unicode text substitution or
/// standard LaTeX macro set draws by default, so it's hand-drawn with
/// `Canvas`/`Path` instead of going through `MathExpressionBeautifier`.
struct LongDivisionView: View {
    let dividend: String
    let divisor: String

    private let digitFont = Font.system(size: 20, weight: .medium, design: .monospaced)
    private let padding: CGFloat = 6

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(divisor)
                .font(digitFont)
                .padding(.trailing, 8)
                .padding(.top, padding + 2)

            Canvas { context, size in
                let barY: CGFloat = padding
                let cornerX: CGFloat = 2

                var bracket = Path()
                // Vertical stroke of the corner bracket.
                bracket.move(to: CGPoint(x: cornerX, y: 0))
                bracket.addLine(to: CGPoint(x: cornerX, y: size.height))
                // Horizontal bar over the dividend.
                bracket.move(to: CGPoint(x: cornerX, y: barY))
                bracket.addLine(to: CGPoint(x: size.width, y: barY))

                context.stroke(bracket, with: .color(.primary), lineWidth: 1.5)
            }
            .frame(height: 32)
            .overlay(alignment: .topLeading) {
                Text(dividend)
                    .font(digitFont)
                    .padding(.leading, 10)
                    .padding(.top, padding + 2)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "\(dividend) divided by \(divisor)"))
    }
}
