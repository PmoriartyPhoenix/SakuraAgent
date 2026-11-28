import SwiftUI

/// Opens the Equation Pad window when the app puts a problem up in it (a
/// standard equation in a message, or what the math solver is working on),
/// and keeps the pad's answer buttons in step with the active mode. A
/// modifier of its own because `MainChatWindowView`'s modifier chain is
/// already at the edge of what the compiler will type-check.
struct EquationPadOpeningModifier: ViewModifier {
    let equationInputCoordinator: EquationInputCoordinator
    let isHomeworkHelperActive: Bool

    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content
            .onChange(of: equationInputCoordinator.openRequest) {
                equationInputCoordinator.isPadOpen = true
                openWindow(id: "equation-pad")
            }
            .onChange(of: isHomeworkHelperActive) { _, isActive in
                // Homework Helper teaches the steps, so the answer buttons switch off.
                equationInputCoordinator.tools.answerToolsEnabled = !isActive
            }
    }
}
