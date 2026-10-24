import SwiftMath
import SwiftUI

/// A thin `NSViewRepresentable` around SwiftMath's `MTMathUILabel`, the
/// Equation Pad's LaTeX renderer (see the plan's note on why: no bundled
/// handwriting module covers math glyphs, but SwiftMath renders the
/// `EquationTextSerializer.latex(_:)` output natively with no web view).
/// Used both for the pad's live preview and for the keypad's button labels.
///
/// Invalid or incomplete LaTeX (expected while a structural template still
/// has an empty `\square` slot, or mid-edit) never crashes `MTMathUILabel` —
/// it records a parse error and leaves the label blank — so this wrapper
/// doesn't need its own validation.
struct MathLabelView: NSViewRepresentable {
    let latex: String
    var fontSize: CGFloat = 20

    func makeNSView(context: Context) -> MTMathUILabel {
        let label = MTMathUILabel()
        label.textAlignment = .center
        label.displayErrorInline = false
        // `.labelColor` is a dynamic system color that re-resolves itself
        // for light/dark mode on every draw, so no manual appearance
        // handling is needed here.
        label.textColor = .labelColor
        label.fontSize = fontSize
        label.latex = latex
        return label
    }

    func updateNSView(_ label: MTMathUILabel, context: Context) {
        if label.latex != latex {
            label.latex = latex
        }
        label.fontSize = fontSize
    }
}
