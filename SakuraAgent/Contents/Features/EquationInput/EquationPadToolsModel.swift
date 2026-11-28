import Foundation
import Observation

/// One sampled point of a graphed function; `y` is `nil` where it is undefined.
nonisolated struct PlotPoint: Equatable, Sendable {
    let x: Double
    let y: Double?
}

nonisolated struct FunctionPlot: Equatable, Sendable {
    /// The function as written, for the graph's title.
    let title: String
    let points: [PlotPoint]
}

/// What the Equation Pad's tool buttons produce: the solver's answer, a graph,
/// or an error, plus the problem currently put up at the top of the pad.
/// Owned by `EquationInputCoordinator`; the views only read it.
@MainActor
@Observable
final class EquationPadToolsModel {
    enum Output: Equatable {
        case none
        /// `latex` for display, `plain` for the selectable text.
        case answer(operation: PadOperation, latex: String, plain: String)
        case failure(String)
    }

    private(set) var shownProblem: ShownProblem?
    private(set) var output: Output = .none
    private(set) var plot: FunctionPlot?
    private(set) var isWorking = false

    var limitPoint = "0"
    var plotLow = "-10"
    var plotHigh = "10"
    /// `false` in Homework Helper: it teaches the steps, so the buttons that
    /// give the answer stay off. Graphs and pictures are always available.
    var answerToolsEnabled = true

    private let solver: PythonMathSolver

    init(solver: PythonMathSolver = PythonMathSolver(commandRunner: PythonEnvironmentCommandRunner(processRunner: FoundationProcessRunner()))) {
        self.solver = solver
    }

    /// Puts a problem at the top of the pad and, for a function of x, graphs it.
    func show(_ problem: ShownProblem) {
        shownProblem = problem
        output = .none
        plot = nil
        if problem.plotsAutomatically {
            Task { await run(.graph, on: problem.plainText) }
        }
    }

    func clearResults() {
        output = .none
        plot = nil
    }

    func run(_ operation: PadOperation, on text: String) async {
        let range = (Double(plotLow) ?? -10)...(Double(plotHigh) ?? 10)
        switch PadMathRequest.build(operation, text: text, limitPoint: limitPoint, plotRange: range) {
        case .failure(let error):
            output = .failure(error.message)
        case .success(let request):
            isWorking = true
            defer { isWorking = false }
            let outcome = await solver.solve(kind: request.kind, expression: request.expression, variable: request.variable)
            switch outcome {
            case .failed(let reason):
                output = .failure(Self.friendly(reason))
            case .solved(let result):
                if operation == .graph {
                    showPlot(result, title: request.expression)
                } else {
                    showAnswer(result, operation: operation, request: request)
                }
            }
        }
    }

    // MARK: - Results

    private func showPlot(_ json: String, title: String) {
        guard let data = json.data(using: .utf8),
              let pairs = try? JSONDecoder().decode([[Double?]].self, from: data)
        else {
            output = .failure(String(localized: "The graph could not be read."))
            return
        }
        let points = pairs.compactMap { pair -> PlotPoint? in
            guard pair.count == 2, let x = pair[0] else { return nil }
            return PlotPoint(x: x, y: pair[1])
        }
        plot = FunctionPlot(title: title, points: points)
        output = .none
    }

    private func showAnswer(_ result: String, operation: PadOperation, request: SolverRequest) {
        let plain: String
        if request.kind == "equation" {
            // "-2, 2" for x → "x = -2 or x = 2"
            let name = request.variable
            plain = result.components(separatedBy: ", ").map { "\(name) = \($0)" }.joined(separator: String(localized: " or "))
        } else {
            plain = result
        }
        output = .answer(operation: operation, latex: PlainMathLatex.latex(from: plain), plain: plain)
    }

    private static func friendly(_ reason: String) -> String {
        if reason.contains("sympy not available") {
            return String(localized: "This needs the math add-on (sympy). Install it from the startup checks.")
        }
        if reason.contains("virtualEnvironmentNotFound") || reason.contains("mathSolverScriptNotFound") {
            return String(localized: "The math solver isn't set up yet. Check the startup status in Settings.")
        }
        return reason
    }
}
