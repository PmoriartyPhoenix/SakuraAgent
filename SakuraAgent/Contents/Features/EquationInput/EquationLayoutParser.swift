import CoreGraphics
import Foundation

/// One committed symbol on the pad's canvas: what `PointCloudRecognizer`
/// decided it was, plus where it landed. `bounds` is in the canvas's own
/// coordinate space, origin top-left, y increasing downward — the same
/// convention `MathSymbolTemplates` is authored in and `TrackpadDrawingView`
/// reports touches in, so "above" always means "smaller `minY`" everywhere
/// in this feature.
nonisolated struct RecognizedGlyph: Equatable, Sendable {
    let symbol: String
    let bounds: CGRect
}

/// Turns the flat, spatially-positioned glyph list a pad session accumulates
/// into an `EquationNode` tree, using position and size alone — never
/// drawing order, since `EquationInputCoordinator` feeds the same list
/// whether a glyph arrived by drawing or by tapping a keypad key (see
/// `EquationNode`'s header comment for why that unification matters).
///
/// This is a heuristic spatial reading, not a formal grammar: it looks for a
/// handful of recognizable shapes (a long division bracket, an
/// unusually-wide minus sign standing in for a fraction bar, a radical, an
/// integral) and falls back to plain left-to-right concatenation — with
/// superscript detection — for everything else. It's tuned to read naturally
/// hand-drawn layouts, not to parse arbitrary scribbles.
nonisolated enum EquationLayoutParser {
    static func parse(_ glyphs: [RecognizedGlyph]) -> EquationNode {
        guard !glyphs.isEmpty else { return .empty }
        guard glyphs.count > 1 else { return .literal(glyphs[0].symbol) }

        let referenceHeight = median(glyphs.map(\.bounds.height))
        let referenceWidth = median(glyphs.map(\.bounds.width))
        let indexed = Array(glyphs.enumerated())
        var claimed = Set<Int>()
        var structural: [(anchorX: CGFloat, node: EquationNode)] = []

        for (index, glyph) in indexed where !claimed.contains(index) {
            switch glyph.symbol {
            case "⟌":
                let divisor = indexed.filter { !claimed.contains($0.offset) && isDivisor($0.element, bracket: glyph) }
                let dividend = indexed.filter { !claimed.contains($0.offset) && isDividend($0.element, bracket: glyph) }
                claimed.insert(index)
                claimed.formUnion(divisor.map(\.offset))
                claimed.formUnion(dividend.map(\.offset))
                structural.append((glyph.bounds.minX, .longDivision(
                    divisor: parse(divisor.map(\.element)),
                    dividend: parse(dividend.map(\.element))
                )))

            case "−" where glyph.bounds.width > referenceWidth * 2.0:
                let above = indexed.filter { !claimed.contains($0.offset) && isStacked($0.element, bar: glyph, above: true, referenceWidth: referenceWidth) }
                let below = indexed.filter { !claimed.contains($0.offset) && isStacked($0.element, bar: glyph, above: false, referenceWidth: referenceWidth) }
                guard !above.isEmpty, !below.isEmpty else { continue } // an ordinary wide minus, not a fraction
                claimed.insert(index)
                claimed.formUnion(above.map(\.offset))
                claimed.formUnion(below.map(\.offset))
                structural.append((glyph.bounds.minX, .fraction(
                    numerator: parse(above.map(\.element)),
                    denominator: parse(below.map(\.element))
                )))

            case "√":
                let radicand = indexed.filter { !claimed.contains($0.offset) && isRadicand($0.element, radical: glyph, referenceHeight: referenceHeight) }
                claimed.insert(index)
                claimed.formUnion(radicand.map(\.offset))
                structural.append((glyph.bounds.minX, .radical(parse(radicand.map(\.element)))))

            case "∫", "∬", "∮":
                let kind: EquationNode.IntegralKind = glyph.symbol == "∬" ? .double : (glyph.symbol == "∮" ? .contour : .single)
                let upper = indexed.filter { !claimed.contains($0.offset) && isIntegralBound($0.element, integral: glyph, referenceHeight: referenceHeight, referenceWidth: referenceWidth, upper: true) }
                let lower = indexed.filter { !claimed.contains($0.offset) && isIntegralBound($0.element, integral: glyph, referenceHeight: referenceHeight, referenceWidth: referenceWidth, upper: false) }
                let boundIndices = Set(upper.map(\.offset) + lower.map(\.offset))
                let integrand = indexed.filter { !claimed.contains($0.offset) && !boundIndices.contains($0.offset) && $0.element.bounds.minX >= glyph.bounds.maxX }
                claimed.insert(index)
                claimed.formUnion(boundIndices)
                claimed.formUnion(integrand.map(\.offset))
                structural.append((glyph.bounds.minX, .integral(
                    kind: kind,
                    lowerBound: lower.isEmpty ? nil : parse(lower.map(\.element)),
                    upperBound: upper.isEmpty ? nil : parse(upper.map(\.element)),
                    integrand: integrand.isEmpty ? .empty : parse(integrand.map(\.element))
                )))

            case "d/dx":
                // Only the keypad's dedicated derivative key ever produces
                // this exact multi-character token — `PointCloudRecognizer`
                // only ever returns single template symbol IDs like a bare
                // `d`, never this composite string — so claiming everything
                // to its right as "the thing being differentiated" is safe:
                // it can never collide with a hand-drawn `d` used as an
                // ordinary variable elsewhere in the same equation.
                let expression = indexed.filter { !claimed.contains($0.offset) && $0.element.bounds.minX >= glyph.bounds.maxX }
                claimed.insert(index)
                claimed.formUnion(expression.map(\.offset))
                structural.append((glyph.bounds.minX, .derivative(
                    variable: "x",
                    expression: expression.isEmpty ? .empty : parse(expression.map(\.element)),
                    order: 1
                )))

            default:
                continue
            }
        }

        let leftovers = indexed.filter { !claimed.contains($0.offset) }.map(\.element)
        return assembleRow(leftovers: leftovers, structural: structural, referenceHeight: referenceHeight)
    }

    // MARK: - Row assembly (plain glyphs + structural nodes, in x order)

    private enum RowItem {
        case glyph(RecognizedGlyph)
        case node(EquationNode)
    }

    private static func assembleRow(leftovers: [RecognizedGlyph], structural: [(anchorX: CGFloat, node: EquationNode)], referenceHeight: CGFloat) -> EquationNode {
        var combined: [(x: CGFloat, item: RowItem)] = leftovers.map { ($0.bounds.minX, .glyph($0)) }
            + structural.map { ($0.anchorX, .node($0.node)) }
        combined.sort { $0.x < $1.x }

        var nodes: [EquationNode] = []
        var i = 0
        while i < combined.count {
            switch combined[i].item {
            case .node(let node):
                nodes.append(node)
                i += 1
            case .glyph(let base):
                var run: [RecognizedGlyph] = []
                var j = i + 1
                while j < combined.count, case .glyph(let candidate) = combined[j].item,
                      isSuperscript(candidate, relativeTo: base, referenceHeight: referenceHeight) {
                    run.append(candidate)
                    j += 1
                }
                if !run.isEmpty {
                    nodes.append(.superscript(base: .literal(base.symbol), exponent: parse(run)))
                    i = j
                    continue
                }
                while j < combined.count, case .glyph(let candidate) = combined[j].item,
                      isSubscript(candidate, relativeTo: base, referenceHeight: referenceHeight) {
                    run.append(candidate)
                    j += 1
                }
                if run.isEmpty {
                    nodes.append(.literal(base.symbol))
                    i += 1
                } else {
                    nodes.append(.subscriptNode(base: .literal(base.symbol), index: parse(run)))
                    i = j
                }
            }
        }
        return nodes.count == 1 ? nodes[0] : .row(nodes)
    }

    // MARK: - Geometric predicates

    private static func isSuperscript(_ glyph: RecognizedGlyph, relativeTo base: RecognizedGlyph, referenceHeight: CGFloat) -> Bool {
        glyph.bounds.height < base.bounds.height * 0.72
            && glyph.bounds.midY < base.bounds.midY - referenceHeight * 0.18
    }

    private static func isSubscript(_ glyph: RecognizedGlyph, relativeTo base: RecognizedGlyph, referenceHeight: CGFloat) -> Bool {
        glyph.bounds.height < base.bounds.height * 0.72
            && glyph.bounds.midY > base.bounds.midY + referenceHeight * 0.18
    }

    private static func isDivisor(_ glyph: RecognizedGlyph, bracket: RecognizedGlyph) -> Bool {
        glyph.bounds.maxX <= bracket.bounds.minX + bracket.bounds.width * 0.15
    }

    private static func isDividend(_ glyph: RecognizedGlyph, bracket: RecognizedGlyph) -> Bool {
        glyph.bounds.minX >= bracket.bounds.minX - bracket.bounds.width * 0.1
            && glyph.bounds.midY < bracket.bounds.midY
    }

    /// Checked by center (`midY`), not full containment (`maxY <=
    /// bar.minY`) — a numerator glyph squeezed into a tight slot above the
    /// bar can still extend close to or slightly past the bar's edge
    /// (`EquationInputCoordinator`'s directed placement scales a drawn
    /// glyph's stroke proportions down for the slot, but doesn't reshape
    /// them to fit a fixed box), and a strict-containment check rejected
    /// those as neither above nor below.
    private static func isStacked(_ glyph: RecognizedGlyph, bar: RecognizedGlyph, above: Bool, referenceWidth: CGFloat) -> Bool {
        let withinReach = glyph.bounds.midX > bar.bounds.minX - referenceWidth && glyph.bounds.midX < bar.bounds.maxX + referenceWidth
        guard withinReach else { return false }
        return above ? glyph.bounds.midY < bar.bounds.midY : glyph.bounds.midY > bar.bounds.midY
    }

    private static func isRadicand(_ glyph: RecognizedGlyph, radical: RecognizedGlyph, referenceHeight: CGFloat) -> Bool {
        glyph.bounds.minX >= radical.bounds.maxX - radical.bounds.width * 0.3
            && abs(glyph.bounds.midY - radical.bounds.midY) < referenceHeight * 1.2
    }

    private static func isIntegralBound(_ glyph: RecognizedGlyph, integral: RecognizedGlyph, referenceHeight: CGFloat, referenceWidth: CGFloat, upper: Bool) -> Bool {
        let isSmall = glyph.bounds.height < referenceHeight * 0.65
        let isNearby = glyph.bounds.minX >= integral.bounds.maxX - referenceWidth * 0.4
            && glyph.bounds.minX <= integral.bounds.maxX + referenceWidth * 1.5
        guard isSmall, isNearby else { return false }
        let midline = integral.bounds.minY + integral.bounds.height * 0.5
        return upper ? glyph.bounds.midY < midline : glyph.bounds.midY > midline
    }

    private static func median(_ values: [CGFloat]) -> CGFloat {
        guard !values.isEmpty else { return 1 }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }
}
