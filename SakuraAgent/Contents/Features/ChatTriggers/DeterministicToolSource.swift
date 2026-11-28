import Foundation
import ManifoldKit

/// Everything `DeterministicToolSource` needs from the chat window, as
/// closures so the tool source stays testable and never reaches into the
/// coordinator itself.
struct DeterministicToolEnvironment: Sendable {
    let mode: @MainActor @Sendable () -> AssistantMode
    let lastAssistantReply: @MainActor @Sendable () -> String?
    let cloudServices: @MainActor @Sendable () -> [ConnectorService]
    let isWebSearchAllowed: @MainActor @Sendable () -> Bool
    /// Adds a line to the Thinking block ("Used the X tool").
    let recordToolUse: @MainActor @Sendable (EnsembleAgentNote) -> Void
    /// Puts the problem the solver is working on up in the Equation Pad.
    let showInEquationPad: @MainActor @Sendable (ShownProblem) -> Void
    let statusHistory: StatusCheckHistory
}

/// Exposes every deterministic action to the orchestrating model as a tool,
/// so a message like "status check" or "translate to japanese: hello" is
/// handled by calling code instead of being guessed at by the model:
/// one tool per built-in chat trigger plus `solve_math`. (Custom triggers are
/// prompt shortcuts, expanded before the message is sent.)
/// The model relays the tool's result as its normal reply.
final class DeterministicToolSource: SessionToolSource {
    private let environment: DeterministicToolEnvironment
    private let triggerSettings: ChatTriggerSettingsStore
    private let actionRunner: ChatTriggerActionRunner
    private let statusProbe: any StatusCheckProbing
    private let mathSolver: PythonMathSolver

    init(
        environment: DeterministicToolEnvironment,
        triggerSettings: ChatTriggerSettingsStore = ChatTriggerSettingsStore(),
        actionRunner: ChatTriggerActionRunner = ChatTriggerActionRunner(),
        statusProbe: any StatusCheckProbing = LiveStatusCheckProbe(),
        mathSolver: PythonMathSolver = PythonMathSolver(commandRunner: PythonEnvironmentCommandRunner(processRunner: FoundationProcessRunner()))
    ) {
        self.environment = environment
        self.triggerSettings = triggerSettings
        self.actionRunner = actionRunner
        self.statusProbe = statusProbe
        self.mathSolver = mathSolver
    }

    // MARK: - Definitions

    func toolDefinitions(for session: ChatSession) async -> [ToolDefinition] {
        var definitions = triggerSettings.allTriggers.filter { $0.kind != .custom }.map { trigger in
            ToolDefinition(
                name: trigger.toolName,
                description: Self.description(for: trigger),
                parameters: trigger.toolTakesText ? Self.textParameters : Self.noParameters
            )
        }
        definitions.append(ToolDefinition(
            name: "solve_math",
            description: """
            Do math exactly with a computer algebra system, from arithmetic up to calculus. Use it for any \
            calculation instead of working it out yourself. `kind` is one of: "arithmetic" (numbers, powers, roots, \
            trig, logs, pi — also geometry formulas with the numbers filled in), "equation" (one unknown; variable \
            "x"), "system" (equations separated by |, variable "x,y"), "expand", "factor", "simplify" (expression \
            only), "derivative" (variable "x"), "integral" (variable "x", or "x,0,1" for a definite one) and \
            "limit" (variable like "x->0"). Use only the kind the problem actually needs.
            """,
            parameters: .object([
                "type": .string("object"),
                "properties": .object([
                    "kind": .object(["type": .string("string"), "description": .string("arithmetic, equation, system, expand, factor, simplify, derivative, integral or limit")]),
                    "expression": .object(["type": .string("string"), "description": .string("The expression, e.g. 12*7+5, x**2 - 4 = 0, (x+1)*(y+3) or x+y=5 | x-y=1")]),
                    "variable": .object(["type": .string("string"), "description": .string("Variable(s): x; x,y for a system; x,0,1 for a definite integral; x->0 for a limit. Leave empty for arithmetic, expand, factor and simplify")])
                ]),
                "required": .array([.string("kind"), .string("expression")])
            ])
        ))
        return definitions
    }

    private static func description(for trigger: ChatTrigger) -> String {
        let phrases = trigger.phrases.prefix(3).map { "\"\($0)\"" }.joined(separator: ", ")
        return "\(trigger.action.instruction) Use this when the user's message is the command \(phrases) (or similar)."
    }

    private static let noParameters: JSONSchemaValue = .object(["type": .string("object"), "properties": .object([:])])
    private static let textParameters: JSONSchemaValue = .object([
        "type": .string("object"),
        "properties": .object([
            "text": .object(["type": .string("string"), "description": .string("The text to act on. Leave empty to use your previous reply.")])
        ])
    ])

    // MARK: - Running

    func resolve(toolName: String, arguments: String, session: ChatSession) async throws -> ToolResult {
        let json = (arguments.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) ?? [:]
        if toolName == "solve_math" {
            return await solveMath(arguments: json, toolName: toolName)
        }
        guard let trigger = triggerSettings.allTriggers.first(where: { $0.kind != .custom && $0.toolName == toolName }) else {
            return ToolResult(callId: toolName, content: "Unknown tool: \(toolName)", errorKind: .unknownTool)
        }
        let suppliedText = (json["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let content: String
        switch trigger.kind {
        case .statusCheck: content = await runStatusCheck()
        case .statusCheckResults: content = await lastStatusCheck()
        case .translate, .kanjiLookup, .custom: content = await transform(trigger, text: suppliedText)
        }
        await announce(toolName: toolName, summary: trigger.action.summary)
        return ToolResult(callId: toolName, content: content)
    }

    /// What `math_solver.py` accepts as `kind`.
    private static let mathKinds = ["arithmetic", "equation", "system", "expand", "factor", "simplify", "derivative", "integral", "limit"]

    private func solveMath(arguments: [String: Any], toolName: String) async -> ToolResult {
        guard let kind = arguments["kind"] as? String, Self.mathKinds.contains(kind),
              let expression = arguments["expression"] as? String, !expression.isEmpty
        else { return ToolResult(callId: toolName, content: "Invalid arguments", errorKind: .invalidArguments) }
        let outcome = await mathSolver.solve(kind: kind, expression: expression, variable: (arguments["variable"] as? String) ?? "")
        await announce(toolName: toolName, summary: "\(expression)")
        // Only the problem goes up in the pad, never the answer.
        await MainActor.run { environment.showInEquationPad(ShownProblem(plainText: expression)) }
        switch outcome {
        case .solved(let result): return ToolResult(callId: toolName, content: result)
        case .failed(let reason): return ToolResult(callId: toolName, content: "The solver couldn't solve it: \(reason)")
        }
    }

    /// Runs the check for the model's own turn, so the "is chat busy?" step is skipped.
    private func runStatusCheck() async -> String {
        let (cloud, searchAllowed) = await MainActor.run { (environment.cloudServices(), environment.isWebSearchAllowed()) }
        let steps = await StatusCheckRunner(probe: statusProbe).run(
            includesChatActivityStep: false,
            isChatBusy: false,
            cloudServices: cloud,
            isWebSearchAllowedInMode: searchAllowed
        ) { _ in }
        await MainActor.run { environment.statusHistory.lastSteps = steps }
        return await MainActor.run { StatusCheckRunner.modelText(for: steps) }
    }

    /// The last check again; runs one first if none has been run yet.
    private func lastStatusCheck() async -> String {
        if let steps = await MainActor.run(body: { environment.statusHistory.lastSteps }) {
            return await MainActor.run { StatusCheckRunner.modelText(for: steps) }
        }
        return await runStatusCheck()
    }

    /// Translation, kanji lookup, or a custom instruction, dictionary-first.
    private func transform(_ trigger: ChatTrigger, text suppliedText: String?) async -> String {
        let (mode, lastReply) = await MainActor.run { (environment.mode(), environment.lastAssistantReply()) }
        let text = (suppliedText?.isEmpty == false ? suppliedText : lastReply) ?? ""
        guard !text.isEmpty else { return "There is no text to work on yet." }
        // Homework Helper never hands over a kanji answer — it teaches the lookup method.
        if trigger.kind == .kanjiLookup,
           case .teachLookupMethod(let prompt) = KanjiLookupModeBehavior.behavior(for: mode, lookupSubject: "\"\(text)\"") {
            return "Do not give the answer. Teach the user the method instead: \(prompt)"
        }
        guard let result = await actionRunner.run(action: trigger.action, kind: trigger.kind, on: text) else {
            return "That didn't work — the dictionary had nothing and the model couldn't do it."
        }
        return result
    }

    @MainActor
    private func announce(toolName: String, summary: String) {
        environment.recordToolUse(EnsembleAgentNote(kind: .status, title: "Used the \(toolName) tool", text: summary))
    }
}
