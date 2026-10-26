import Foundation

/// The structural tree an equation is built into before it's turned into
/// text. `EquationLayoutParser` is the only thing that builds one, from the
/// flat, spatially-positioned glyph list `EquationInputCoordinator` records —
/// whether a glyph arrived by drawing on the trackpad or by tapping a keypad
/// key. Keypad keys never edit this tree directly; a structural key (e.g.
/// "fraction") just moves the coordinator's pen cursor into a new region of
/// the same flat glyph list, so a fraction bar typed via keypad and digits
/// drawn by hand above/below it are parsed by the exact same spatial rule
/// that a fully hand-drawn fraction would be. That's what keeps drawing and
/// tapping freely mixable without two divergent edit paths to keep in sync.
///
/// `.empty` stands for a slot the parser knows should exist (e.g. a definite
/// integral's bound region) but that has no glyphs in it yet — only possible
/// while a pad session is still in progress; `EquationInputCoordinator`
/// never hands a tree containing `.empty` to Insert.
nonisolated indirect enum EquationNode: Equatable, Sendable {
    /// An unfilled structural slot (renders as `\square` in LaTeX).
    case empty
    /// Ordered left-to-right siblings on one baseline.
    case row([EquationNode])
    /// A single already-canonical glyph: a digit run, a variable, or an
    /// operator/relation/constant symbol — one of `MathSymbolTemplates`'
    /// symbol IDs, which doubles as its Unicode display form.
    case literal(String)
    case superscript(base: EquationNode, exponent: EquationNode)
    case subscriptNode(base: EquationNode, index: EquationNode)
    case fraction(numerator: EquationNode, denominator: EquationNode)
    case radical(EquationNode)
    case integral(kind: IntegralKind, lowerBound: EquationNode?, upperBound: EquationNode?, integrand: EquationNode)
    /// `order` is the number of primes/repetitions (`d/dx`, `d²/dx²`, …).
    case derivative(variable: String, expression: EquationNode, order: Int)
    case partialDerivative(variable: String, expression: EquationNode)
    case limit(variable: String, target: EquationNode, expression: EquationNode)
    case sum(variable: String, lowerBound: EquationNode, upperBound: EquationNode, expression: EquationNode)
    case product(variable: String, lowerBound: EquationNode, upperBound: EquationNode, expression: EquationNode)
    /// `divisor⟌dividend`, e.g. `12⟌144`.
    case longDivision(divisor: EquationNode, dividend: EquationNode)

    nonisolated enum IntegralKind: Equatable, Sendable {
        case single, double, contour
    }

    /// Whether this node or any descendant still has an unfilled slot —
    /// `EquationInputCoordinator` disables Insert while this is true.
    var containsEmptySlot: Bool {
        switch self {
        case .empty:
            return true
        case .row(let items):
            return items.contains { $0.containsEmptySlot }
        case .literal:
            return false
        case .superscript(let base, let exponent):
            return base.containsEmptySlot || exponent.containsEmptySlot
        case .subscriptNode(let base, let index):
            return base.containsEmptySlot || index.containsEmptySlot
        case .fraction(let numerator, let denominator):
            return numerator.containsEmptySlot || denominator.containsEmptySlot
        case .radical(let radicand):
            return radicand.containsEmptySlot
        case .integral(_, let lower, let upper, let integrand):
            return (lower?.containsEmptySlot ?? false) || (upper?.containsEmptySlot ?? false) || integrand.containsEmptySlot
        case .derivative(_, let expression, _), .partialDerivative(_, let expression):
            return expression.containsEmptySlot
        case .limit(_, let target, let expression):
            return target.containsEmptySlot || expression.containsEmptySlot
        case .sum(_, let lower, let upper, let expression), .product(_, let lower, let upper, let expression):
            return lower.containsEmptySlot || upper.containsEmptySlot || expression.containsEmptySlot
        case .longDivision(let divisor, let dividend):
            return divisor.containsEmptySlot || dividend.containsEmptySlot
        }
    }
}
