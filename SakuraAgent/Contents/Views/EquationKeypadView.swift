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
        KeypadKey(id: "int", labelLatex: "\\int", help: String(localized: "Integral")) { $0.insertLiteral("∫") },
        KeypadKey(id: "intab", labelLatex: "\\int_a^b", help: String(localized: "Definite integral")) { $0.insertDefiniteIntegral() },
        KeypadKey(id: "iint", labelLatex: "\\iint", help: String(localized: "Double integral")) { $0.insertLiteral("∬") },
        KeypadKey(id: "oint", labelLatex: "\\oint", help: String(localized: "Contour integral")) { $0.insertLiteral("∮") },
        KeypadKey(id: "ddx", labelLatex: "\\frac{d}{dx}", help: String(localized: "Derivative")) { $0.insertLiteral("d/dx") },
        KeypadKey(id: "partial", labelLatex: "\\partial", help: String(localized: "Partial derivative")) { $0.insertLiteral("∂") },
        KeypadKey(id: "lim", labelLatex: "\\lim", help: String(localized: "Limit")) { $0.insertLiteral("lim") },
        KeypadKey(id: "sum", labelLatex: "\\sum", help: String(localized: "Sum")) { $0.insertLiteral("Σ") },
        KeypadKey(id: "prod", labelLatex: "\\prod", help: String(localized: "Product")) { $0.insertLiteral("Π") },
        KeypadKey(id: "sqrt", labelLatex: "\\sqrt{}", help: String(localized: "Square root")) { $0.insertLiteral("√") },
        KeypadKey(id: "frac", labelLatex: "\\frac{a}{b}", help: String(localized: "Fraction")) { $0.insertFractionTemplate() },
        KeypadKey(id: "exp", labelLatex: "x^n", help: String(localized: "Exponent")) { $0.insertExponentShortcut() },
        KeypadKey(id: "sub", labelLatex: "x_n", help: String(localized: "Subscript")) { $0.insertSubscriptShortcut() },
        KeypadKey(id: "longdiv", plainText: "⟌", help: String(localized: "Long division")) { $0.insertLongDivisionTemplate() },
        KeypadKey(id: "lparen", labelLatex: "(", help: String(localized: "Open parenthesis")) { $0.insertLiteral("(") },
        KeypadKey(id: "rparen", labelLatex: ")", help: String(localized: "Close parenthesis")) { $0.insertLiteral(")") },
        KeypadKey(id: "pi", labelLatex: "\\pi", help: String(localized: "Pi")) { $0.insertLiteral("π") },
        KeypadKey(id: "infty", labelLatex: "\\infty", help: String(localized: "Infinity")) { $0.insertLiteral("∞") },
        KeypadKey(id: "theta", labelLatex: "\\theta", help: String(localized: "Theta")) { $0.insertLiteral("θ") },
        KeypadKey(id: "pm", labelLatex: "\\pm", help: String(localized: "Plus or minus")) { $0.insertLiteral("±") },
        KeypadKey(id: "le", labelLatex: "\\leq", help: String(localized: "Less than or equal to")) { $0.insertLiteral("≤") },
        KeypadKey(id: "ge", labelLatex: "\\geq", help: String(localized: "Greater than or equal to")) { $0.insertLiteral("≥") },
        KeypadKey(id: "ne", labelLatex: "\\neq", help: String(localized: "Not equal to")) { $0.insertLiteral("≠") },
        KeypadKey(id: "approx", labelLatex: "\\approx", help: String(localized: "Approximately equal to")) { $0.insertLiteral("≈") },
        KeypadKey(id: "to", labelLatex: "\\to", help: String(localized: "Arrow")) { $0.insertLiteral("→") },
        KeypadKey(id: "deg", labelLatex: "^{\\circ}", help: String(localized: "Degree")) { $0.insertLiteral("°") },
        KeypadKey(id: "fact", labelLatex: "!", help: String(localized: "Factorial")) { $0.insertLiteral("!") },
    ]
}
