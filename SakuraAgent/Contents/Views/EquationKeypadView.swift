import SwiftUI

/// The scientific-calculator-style fallback for the Equation Pad: every key
/// either drops a literal symbol in at the pen cursor or inserts a
/// structural template (fraction, definite integral, exponent) the same way
/// a drawn symbol would — see `EquationInputCoordinator`'s header for why
/// drawing and tapping share one glyph list. This is also how a
/// misrecognized drawn symbol gets corrected: undo it, then tap the right key.
struct EquationKeypadView: View {
    let coordinator: EquationInputCoordinator

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 5)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(Self.keys) { key in
                Button {
                    key.action(coordinator)
                } label: {
                    keyLabel(key)
                        .frame(maxWidth: .infinity, minHeight: 26)
                }
                .buttonStyle(.bordered)
                .help(key.help)
                .accessibilityLabel(key.help)
            }
        }
    }

    @ViewBuilder
    private func keyLabel(_ key: KeypadKey) -> some View {
        if let plainText = key.plainText {
            Text(plainText).font(.system(size: 17))
        } else {
            MathLabelView(latex: key.labelLatex, fontSize: 15)
        }
    }

    private struct KeypadKey: Identifiable {
        let id: String
        var labelLatex: String = ""
        var plainText: String?
        let help: String
        let action: (EquationInputCoordinator) -> Void
    }

    private static let keys: [KeypadKey] = [
        KeypadKey(id: "int", labelLatex: "\\int", help: appString("Integral")) { $0.insertLiteral("∫") },
        KeypadKey(id: "intab", labelLatex: "\\int_a^b", help: appString("Definite integral")) { $0.insertDefiniteIntegral() },
        KeypadKey(id: "iint", labelLatex: "\\iint", help: appString("Double integral")) { $0.insertLiteral("∬") },
        KeypadKey(id: "oint", labelLatex: "\\oint", help: appString("Contour integral")) { $0.insertLiteral("∮") },
        KeypadKey(id: "ddx", labelLatex: "\\frac{d}{dx}", help: appString("Derivative")) { $0.insertLiteral("d/dx") },
        KeypadKey(id: "partial", labelLatex: "\\partial", help: appString("Partial derivative")) { $0.insertLiteral("∂") },
        KeypadKey(id: "lim", labelLatex: "\\lim", help: appString("Limit")) { $0.insertLiteral("lim") },
        KeypadKey(id: "sum", labelLatex: "\\sum", help: appString("Sum")) { $0.insertLiteral("Σ") },
        KeypadKey(id: "prod", labelLatex: "\\prod", help: appString("Product")) { $0.insertLiteral("Π") },
        KeypadKey(id: "sqrt", labelLatex: "\\sqrt{}", help: appString("Square root")) { $0.insertLiteral("√") },
        KeypadKey(id: "frac", labelLatex: "\\frac{a}{b}", help: appString("Fraction")) { $0.insertFractionTemplate() },
        KeypadKey(id: "exp", labelLatex: "x^n", help: appString("Exponent")) { $0.insertExponentShortcut() },
        KeypadKey(id: "sub", labelLatex: "x_n", help: appString("Subscript")) { $0.insertSubscriptShortcut() },
        KeypadKey(id: "longdiv", plainText: "⟌", help: appString("Long division")) { $0.insertLongDivisionTemplate() },
        KeypadKey(id: "lparen", labelLatex: "(", help: appString("Open parenthesis")) { $0.insertLiteral("(") },
        KeypadKey(id: "rparen", labelLatex: ")", help: appString("Close parenthesis")) { $0.insertLiteral(")") },
        KeypadKey(id: "pi", labelLatex: "\\pi", help: appString("Pi")) { $0.insertLiteral("π") },
        KeypadKey(id: "infty", labelLatex: "\\infty", help: appString("Infinity")) { $0.insertLiteral("∞") },
        KeypadKey(id: "theta", labelLatex: "\\theta", help: appString("Theta")) { $0.insertLiteral("θ") },
        KeypadKey(id: "pm", labelLatex: "\\pm", help: appString("Plus or minus")) { $0.insertLiteral("±") },
        KeypadKey(id: "le", labelLatex: "\\leq", help: appString("Less than or equal to")) { $0.insertLiteral("≤") },
        KeypadKey(id: "ge", labelLatex: "\\geq", help: appString("Greater than or equal to")) { $0.insertLiteral("≥") },
        KeypadKey(id: "ne", labelLatex: "\\neq", help: appString("Not equal to")) { $0.insertLiteral("≠") },
        KeypadKey(id: "approx", labelLatex: "\\approx", help: appString("Approximately equal to")) { $0.insertLiteral("≈") },
        KeypadKey(id: "to", labelLatex: "\\to", help: appString("Arrow")) { $0.insertLiteral("→") },
        KeypadKey(id: "deg", labelLatex: "^{\\circ}", help: appString("Degree")) { $0.insertLiteral("°") },
        KeypadKey(id: "fact", labelLatex: "!", help: appString("Factorial")) { $0.insertLiteral("!") },
    ]
}
