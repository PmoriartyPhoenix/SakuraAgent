import SwiftUI

/// Opened by the EQ button (`MainChatWindowView`), the same sibling-`Window`
/// relationship `DictationWindowView` has to the mic button: a trackpad
/// drawing surface, a candidate bar for fixing a misrecognized symbol, a
/// typeset preview, and the scientific keypad fallback. Also opened by the
/// app itself to show a problem (`EquationInputCoordinator.show`), and has
/// tool buttons that run the written equation through the math solver, graph
/// it, or draw the picture for a standard geometry formula.
struct EquationPadWindowView: View {
    let coordinator: EquationInputCoordinator

    @Environment(\.dismiss) private var dismiss

    private var tools: EquationPadToolsModel { coordinator.tools }

    /// The picture for what's written, or for the problem put up at the top.
    private var figure: GeometryFigure? {
        GeometryFigureRecognizer.recognize(coordinator.workingText) ?? tools.shownProblem?.figure
    }

    var body: some View {
        VStack(spacing: 12) {
            if let problem = tools.shownProblem {
                problemHeader(problem)
            }

            TrackpadDrawingView(coordinator: coordinator)
                .frame(minWidth: 420, minHeight: 170)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator))

            candidateBar

            HStack(alignment: .top, spacing: 16) {
                previewSection
                EquationKeypadView(coordinator: coordinator)
                    .frame(width: 230)
            }

            toolsRow
            resultsPanel

            actionButtons
        }
        .padding()
        .frame(minWidth: 700, minHeight: 700)
        .onExitCommand { dismiss() }
        .onDisappear {
            coordinator.isPadOpen = false
        }
    }

    // MARK: - Problem put up by the app

    private func problemHeader(_ problem: ShownProblem) -> some View {
        HStack {
            Text(String(localized: "Problem"))
                .font(.caption)
                .foregroundStyle(.secondary)
            MathLabelView(latex: problem.latex, fontSize: 30)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(String(localized: "Problem: \(problem.plainText)"))
    }

    /// Reserves its row's height even when empty so the keypad and preview
    /// below don't jump up and down as symbols commit.
    @ViewBuilder
    private var candidateBar: some View {
        HStack(spacing: 6) {
            if coordinator.candidates.isEmpty {
                Text(String(localized: "Draw a symbol, or use the keypad."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(coordinator.candidates, id: \.symbol) { candidate in
                    Button(candidate.symbol) {
                        coordinator.selectCandidate(candidate.symbol)
                    }
                    .help(String(localized: "Insert \(candidate.symbol)"))
                    .buttonStyle(.bordered)
                }
            }
            Spacer()
        }
        .frame(height: 28)
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Preview"))
                .font(.caption)
                .foregroundStyle(.secondary)

            Group {
                if let parts = coordinator.longDivisionParts {
                    LongDivisionView(dividend: parts.dividend, divisor: parts.divisor)
                } else {
                    MathLabelView(latex: coordinator.liveLatex, fontSize: 28)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 70, alignment: .leading)

            Divider()

            Text(String(localized: "Sakura will read:"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(coordinator.liveLLMText.isEmpty ? "—" : coordinator.liveLLMText)
                .font(.callout.monospaced())
                .lineLimit(3)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Solver tools

    private var toolsRow: some View {
        @Bindable var tools = coordinator.tools
        return HStack(spacing: 8) {
            ForEach(PadOperation.allCases.filter { $0 != .graph }, id: \.self) { operation in
                Button(operation.title) { run(operation) }
                    .disabled(isDisabled(operation))
                    .help(helpText(for: operation))
            }
            TextField(String(localized: "x →"), text: $tools.limitPoint)
                .textFieldStyle(.roundedBorder)
                .frame(width: 54)
                .help(String(localized: "The value x approaches, for Limit. Use oo for infinity."))
            Spacer()
            Button(PadOperation.graph.title) { run(.graph) }
            .help(String(localized: "Plot the graph of the equation"))
                .disabled(isDisabled(.graph))
            TextField("", text: $tools.plotLow)
                .textFieldStyle(.roundedBorder)
                .frame(width: 46)
                .help(String(localized: "Graph from x ="))
            Text("…")
            TextField("", text: $tools.plotHigh)
                .textFieldStyle(.roundedBorder)
                .frame(width: 46)
                .help(String(localized: "Graph to x ="))
        }
    }

    private func run(_ operation: PadOperation) {
        let text = coordinator.workingText
        Task { await coordinator.tools.run(operation, on: text) }
    }

    private func isDisabled(_ operation: PadOperation) -> Bool {
        tools.isWorking || coordinator.workingText.isEmpty || (operation.givesAnAnswer && !tools.answerToolsEnabled)
    }

    private func helpText(for operation: PadOperation) -> String {
        operation.givesAnAnswer && !tools.answerToolsEnabled
            ? String(localized: "Homework Helper teaches the steps instead of giving the answer. Ask it to walk you through this.")
            : operation.title
    }

    // MARK: - Results

    @ViewBuilder
    private var resultsPanel: some View {
        let hasAnswer = tools.output != .none
        if hasAnswer || tools.plot != nil || figure != nil || tools.isWorking {
            HStack(alignment: .top, spacing: 16) {
                answerView
                    .frame(maxWidth: tools.plot == nil && figure == nil ? .infinity : 240, alignment: .topLeading)
                if let plot = tools.plot {
                    FunctionGraphView(plot: plot)
                        .frame(maxWidth: .infinity)
                }
                if let figure {
                    GeometryFigureView(figure: figure)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 210)
            .padding(8)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    @ViewBuilder
    private var answerView: some View {
        if tools.isWorking {
            ProgressView()
        } else {
            switch tools.output {
            case .none:
                EmptyView()
            case .answer(let operation, let latex, let plain):
                VStack(alignment: .leading, spacing: 6) {
                    Text(operation.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    MathLabelView(latex: latex, fontSize: 26)
                        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                    Text(plain)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                }
            case .failure(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Actions

    private var actionButtons: some View {
        HStack {
            Button(String(localized: "Undo")) {
                coordinator.undoLastSymbol()
            }
            .help(String(localized: "Undo the last stroke"))
            Button(String(localized: "Clear")) {
                coordinator.clear()
                coordinator.tools.clearResults()
            }
            .help(String(localized: "Clear the whole drawing"))
            Spacer()
            Button(String(localized: "Space")) {
                coordinator.advanceOrCommit()
            }
            .help(String(localized: "Insert a space"))
            .keyboardShortcut(.space, modifiers: [])
            Button(String(localized: "Insert")) {
                coordinator.insert()
            }
            .help(String(localized: "Insert this equation into the chat message"))
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(!coordinator.canInsert)
            Button(String(localized: "Done")) {
                dismiss()
            }
            .help(String(localized: "Close the equation pad"))
        }
    }
}
