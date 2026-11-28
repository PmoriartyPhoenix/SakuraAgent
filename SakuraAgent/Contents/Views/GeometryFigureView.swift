import SwiftUI

/// Draws a `GeometryFigure` in the Equation Pad: for the Pythagorean theorem a
/// right triangle with a labeled square on each side, for the circle formulas
/// a circle with its radius or diameter, and for the flat-shape area formulas
/// the shape with its measurements.
struct GeometryFigureView: View {
    let figure: GeometryFigure

    var body: some View {
        VStack(spacing: 6) {
            Canvas { context, size in
                switch figure {
                case .pythagorean(let legA, let legB, let hypotenuse, let areaA, let areaB, let areaC, let lengthA, let lengthB):
                    drawPythagorean(&context, size, legA, legB, hypotenuse, areaA, areaB, areaC, lengthA, lengthB)
                case .circle(let formula, let letter):
                    drawCircle(&context, size, formula, letter)
                case .rectangle(let width, let height):
                    drawRectangle(&context, size, width, height)
                case .triangle(let base, let height):
                    drawTriangle(&context, size, base, height)
                case .square(let side):
                    drawSquare(&context, size, side)
                }
            }
            Text(figure.caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - Shared drawing helpers

    private func label(_ text: String, at point: CGPoint, in context: inout GraphicsContext, size: Font = .caption) {
        context.draw(Text(text).font(size).foregroundStyle(.primary), at: point)
    }

    private func fillAndStroke(_ path: Path, color: Color, in context: inout GraphicsContext) {
        context.fill(path, with: .color(color.opacity(0.22)))
        context.stroke(path, with: .color(color), lineWidth: 1.5)
    }

    // MARK: - Pythagorean theorem

    /// Math coordinates (y up) with the right angle at the origin: leg A runs
    /// right, leg B runs up, and a square is built outward on each side.
    private func drawPythagorean(
        _ context: inout GraphicsContext, _ size: CGSize,
        _ legA: String, _ legB: String, _ hypotenuse: String,
        _ areaA: String, _ areaB: String, _ areaC: String,
        _ lengthA: Double, _ lengthB: Double
    ) {
        // Keep the triangle readable even for lopsided numbers.
        let a = max(lengthA, 0.1)
        let b = max(lengthB, 0.1)
        let ratio = min(max(a / b, 0.4), 2.5)
        let la = ratio >= 1 ? 1.0 : ratio
        let lb = ratio >= 1 ? 1.0 / ratio : 1.0

        // Corners of everything, in math coordinates.
        let squareA = [CGPoint(x: 0, y: 0), CGPoint(x: la, y: 0), CGPoint(x: la, y: -la), CGPoint(x: 0, y: -la)]
        let squareB = [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: lb), CGPoint(x: -lb, y: lb), CGPoint(x: -lb, y: 0)]
        let squareC = [CGPoint(x: la, y: 0), CGPoint(x: 0, y: lb), CGPoint(x: lb, y: lb + la), CGPoint(x: la + lb, y: la)]
        let all = squareA + squareB + squareC
        let minX = all.map(\.x).min() ?? 0, maxX = all.map(\.x).max() ?? 1
        let minY = all.map(\.y).min() ?? 0, maxY = all.map(\.y).max() ?? 1

        let margin: CGFloat = 14
        let scale = min((size.width - 2 * margin) / (maxX - minX), (size.height - 2 * margin) / (maxY - minY))
        let originX = margin + (size.width - 2 * margin - (maxX - minX) * scale) / 2 - minX * scale
        let originY = margin + (size.height - 2 * margin - (maxY - minY) * scale) / 2 + maxY * scale
        func screen(_ point: CGPoint) -> CGPoint { CGPoint(x: originX + point.x * scale, y: originY - point.y * scale) }
        func polygon(_ corners: [CGPoint]) -> Path {
            var path = Path()
            path.move(to: screen(corners[0]))
            corners.dropFirst().forEach { path.addLine(to: screen($0)) }
            path.closeSubpath()
            return path
        }
        func center(_ corners: [CGPoint]) -> CGPoint {
            screen(CGPoint(x: corners.map(\.x).reduce(0, +) / 4, y: corners.map(\.y).reduce(0, +) / 4))
        }

        fillAndStroke(polygon(squareA), color: .blue, in: &context)
        fillAndStroke(polygon(squareB), color: .green, in: &context)
        fillAndStroke(polygon(squareC), color: .orange, in: &context)

        let triangle = [CGPoint(x: 0, y: 0), CGPoint(x: la, y: 0), CGPoint(x: 0, y: lb)]
        context.fill(polygon(triangle), with: .color(.gray.opacity(0.25)))
        context.stroke(polygon(triangle), with: .color(.primary), lineWidth: 2)

        // Little square marking the right angle.
        let mark: CGFloat = 0.1
        var rightAngle = Path()
        rightAngle.move(to: screen(CGPoint(x: mark, y: 0)))
        rightAngle.addLine(to: screen(CGPoint(x: mark, y: mark)))
        rightAngle.addLine(to: screen(CGPoint(x: 0, y: mark)))
        context.stroke(rightAngle, with: .color(.primary), lineWidth: 1)

        label("\(legA)  →  \(areaA)", at: center(squareA), in: &context)
        label("\(legB)  →  \(areaB)", at: center(squareB), in: &context)
        label("\(hypotenuse)  →  \(areaC)", at: center(squareC), in: &context)
    }

    // MARK: - Circle

    private func drawCircle(_ context: inout GraphicsContext, _ size: CGSize, _ formula: GeometryFigure.CircleFormula, _ letter: String) {
        let diameter = min(size.width, size.height) - 36
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let rect = CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
        let circle = Path(ellipseIn: rect)

        switch formula {
        case .area:
            fillAndStroke(circle, color: .blue, in: &context)
            drawRadius(&context, center: center, radius: diameter / 2, letter: letter)
            label("A = π\(letter)²", at: CGPoint(x: center.x, y: center.y + diameter / 4), in: &context)
        case .circumferenceFromRadius:
            context.stroke(circle, with: .color(.orange), lineWidth: 4)
            drawRadius(&context, center: center, radius: diameter / 2, letter: letter)
            label("C = 2π\(letter)", at: CGPoint(x: center.x, y: center.y + diameter / 4), in: &context)
        case .circumferenceFromDiameter:
            context.stroke(circle, with: .color(.orange), lineWidth: 4)
            var line = Path()
            line.move(to: CGPoint(x: rect.minX, y: center.y))
            line.addLine(to: CGPoint(x: rect.maxX, y: center.y))
            context.stroke(line, with: .color(.primary), lineWidth: 2)
            label(letter, at: CGPoint(x: center.x, y: center.y - 10), in: &context)
            label("C = π\(letter)", at: CGPoint(x: center.x, y: center.y + diameter / 4), in: &context)
        }
        context.fill(Path(ellipseIn: CGRect(x: center.x - 2.5, y: center.y - 2.5, width: 5, height: 5)), with: .color(.primary))
    }

    private func drawRadius(_ context: inout GraphicsContext, center: CGPoint, radius: CGFloat, letter: String) {
        var line = Path()
        line.move(to: center)
        line.addLine(to: CGPoint(x: center.x + radius, y: center.y))
        context.stroke(line, with: .color(.primary), lineWidth: 2)
        label(letter, at: CGPoint(x: center.x + radius / 2, y: center.y - 10), in: &context)
    }

    // MARK: - Flat shapes

    private func drawRectangle(_ context: inout GraphicsContext, _ size: CGSize, _ width: String, _ height: String) {
        let w = min(size.width - 60, 220), h = min(size.height - 50, 130)
        let rect = CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
        fillAndStroke(Path(rect), color: .blue, in: &context)
        label(width, at: CGPoint(x: rect.midX, y: rect.maxY + 12), in: &context)
        label(height, at: CGPoint(x: rect.minX - 12, y: rect.midY), in: &context)
        label("A = \(width) × \(height)", at: CGPoint(x: rect.midX, y: rect.midY), in: &context)
    }

    private func drawSquare(_ context: inout GraphicsContext, _ size: CGSize, _ side: String) {
        let s = min(size.width, size.height) - 50
        let rect = CGRect(x: (size.width - s) / 2, y: (size.height - s) / 2, width: s, height: s)
        fillAndStroke(Path(rect), color: .blue, in: &context)
        label(side, at: CGPoint(x: rect.midX, y: rect.maxY + 12), in: &context)
        label(side, at: CGPoint(x: rect.minX - 12, y: rect.midY), in: &context)
        label("A = \(side)²", at: CGPoint(x: rect.midX, y: rect.midY), in: &context)
    }

    private func drawTriangle(_ context: inout GraphicsContext, _ size: CGSize, _ base: String, _ height: String) {
        let w = min(size.width - 60, 220), h = min(size.height - 50, 130)
        let left = CGPoint(x: (size.width - w) / 2, y: (size.height + h) / 2)
        let right = CGPoint(x: left.x + w, y: left.y)
        let top = CGPoint(x: left.x + w * 0.35, y: left.y - h)
        var path = Path()
        path.move(to: left)
        path.addLine(to: right)
        path.addLine(to: top)
        path.closeSubpath()
        fillAndStroke(path, color: .green, in: &context)

        var dashed = Path()
        dashed.move(to: top)
        dashed.addLine(to: CGPoint(x: top.x, y: left.y))
        context.stroke(dashed, with: .color(.primary), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        label(base, at: CGPoint(x: (left.x + right.x) / 2, y: left.y + 12), in: &context)
        label(height, at: CGPoint(x: top.x + 10, y: (top.y + left.y) / 2), in: &context)
        label("A = ½ × \(base) × \(height)", at: CGPoint(x: (left.x + right.x) / 2 + 20, y: left.y - h / 3), in: &context)
    }
}
