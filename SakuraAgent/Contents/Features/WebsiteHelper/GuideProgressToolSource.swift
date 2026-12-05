import Foundation
import ManifoldKit

/// The sections and steps the model read out of a how-to guide, as it hands them to
/// `set_guide_outline`. Pure data, so parsing and plan-building are tested without the tool.
nonisolated struct GuideOutline: Equatable, Sendable {
    struct Section: Equatable, Sendable {
        let title: String
        let steps: [String]
    }

    static let maximumSections = 15
    static let maximumStepsPerSection = 30
    static let maximumTitleLength = 140

    let title: String?
    let sections: [Section]
    /// The model saying the user wants to start over, so an existing guide with progress may be replaced.
    let replace: Bool

    /// `nil` when the arguments aren't a JSON object or hold no step at all. Over-long lists and
    /// titles are trimmed rather than rejected.
    static func parse(_ arguments: String) -> GuideOutline? {
        guard
            let data = arguments.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let rawSections = json["sections"] as? [[String: Any]]
        else { return nil }
        let sections = rawSections.prefix(maximumSections).compactMap { raw -> Section? in
            guard let title = cleaned(raw["title"] as? String) else { return nil }
            let steps = (raw["steps"] as? [Any] ?? []).prefix(maximumStepsPerSection).compactMap { rawStep -> String? in
                if let text = rawStep as? String { return cleaned(text) }
                if let object = rawStep as? [String: Any] { return cleaned(object["title"] as? String) }
                return nil
            }
            return steps.isEmpty ? nil : Section(title: title, steps: steps)
        }
        guard !sections.isEmpty else { return nil }
        return GuideOutline(title: cleaned(json["title"] as? String), sections: sections, replace: json["replace"] as? Bool ?? false)
    }

    private static func cleaned(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maximumTitleLength))
    }

    /// Short, stable ids the model can quote back: "1" for a section, "1.2" for its second step.
    func makePlan(fileName: String, now: Date = Date()) -> WebsitePlan {
        WebsitePlan(
            id: UUID().uuidString,
            fileName: fileName,
            importDate: now,
            sections: sections.enumerated().map { sectionIndex, section in
                WebsitePlanSection(
                    id: "\(sectionIndex + 1)",
                    title: section.title,
                    steps: section.steps.enumerated().map { stepIndex, title in
                        WebsitePlanStep(id: "\(sectionIndex + 1).\(stepIndex + 1)", title: title)
                    }
                )
            },
            currentStepID: nil
        )
    }
}

/// Lets the Website Helper's model keep the Guide panel in step with the conversation: lay out the
/// guide as sections and steps once, then mark steps started or done as the user works through
/// them. The model only ever changes progress state here; it never acts on the guide's text.
@MainActor
final class GuideProgressToolSource: SessionToolSource {
    nonisolated static let outlineToolName = "set_guide_outline"
    nonisolated static let progressToolName = "update_guide_progress"

    private let controller: @MainActor () -> WebsitePlanProgressController?
    /// Names the guide in the panel when the model gives no title (normally the attached file).
    private let defaultTitle: @MainActor () -> String

    init(controller: @escaping @MainActor () -> WebsitePlanProgressController?, defaultTitle: @escaping @MainActor () -> String) {
        self.controller = controller
        self.defaultTitle = defaultTitle
    }

    nonisolated func toolDefinitions(for session: ChatSession) async -> [ToolDefinition] {
        [
            ToolDefinition(
                name: Self.outlineToolName,
                description: """
                Record the how-to guide's sections and steps so the user sees them in the Guide panel \
                (a toolbar button) with their progress. Call it once, right after you have read the guide \
                and given your overview. Write each step as a short action in the user's language; add the \
                small steps the guide leaves out. The result lists each step's id. Do not call it again \
                unless the user asks to start over.
                """,
                parameters: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "title": .object([
                            "type": .string("string"),
                            "description": .string("A short name for the guide. Optional.")
                        ]),
                        "sections": .object([
                            "type": .string("array"),
                            "description": .string("The guide's sections, in order."),
                            "items": .object([
                                "type": .string("object"),
                                "properties": .object([
                                    "title": .object(["type": .string("string")]),
                                    "steps": .object([
                                        "type": .string("array"),
                                        "items": .object(["type": .string("string")])
                                    ])
                                ]),
                                "required": .array([.string("title"), .string("steps")])
                            ])
                        ]),
                        "replace": .object([
                            "type": .string("boolean"),
                            "description": .string("Only true when the user asked to start over and replace the current guide.")
                        ])
                    ]),
                    "required": .array([.string("sections")])
                ])
            ),
            ToolDefinition(
                name: Self.progressToolName,
                description: """
                Update one step's progress in the Guide panel. Use "in_progress" when you start walking the \
                user through a step, "completed" once they confirm it is done, and "not_started" to put it \
                back. Refer to the step by its id (such as "2.1") or its title.
                """,
                parameters: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "step": .object([
                            "type": .string("string"),
                            "description": .string("The step's id or title.")
                        ]),
                        "status": .object([
                            "type": .string("string"),
                            "enum": .array([.string("in_progress"), .string("completed"), .string("not_started")])
                        ])
                    ]),
                    "required": .array([.string("step"), .string("status")])
                ])
            )
        ]
    }

    nonisolated func resolve(toolName: String, arguments: String, session: ChatSession) async throws -> ToolResult {
        switch toolName {
        case Self.outlineToolName:
            guard let outline = GuideOutline.parse(arguments) else {
                return ToolResult(callId: toolName, content: "Invalid arguments: give at least one section with a title and a list of step titles.", errorKind: .invalidArguments)
            }
            return await MainActor.run { ToolResult(callId: toolName, content: setOutline(outline)) }
        case Self.progressToolName:
            guard
                let data = arguments.data(using: .utf8),
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let step = json["step"] as? String,
                let status = json["status"] as? String
            else {
                return ToolResult(callId: toolName, content: "Invalid arguments", errorKind: .invalidArguments)
            }
            return await MainActor.run { ToolResult(callId: toolName, content: updateProgress(step: step, status: status)) }
        default:
            return ToolResult(callId: toolName, content: "Unknown tool: \(toolName)", errorKind: .unknownTool)
        }
    }

    // MARK: - Results

    private func setOutline(_ outline: GuideOutline) -> String {
        guard let controller = controller() else { return "The Guide panel isn't available right now." }
        if let existing = controller.activePlan, existing.allSteps.contains(where: { $0.isComplete || $0.isStarted == true }), !outline.replace {
            return "A guide with progress is already in the Guide panel, so it was kept. Use \(Self.progressToolName) to update it, or call this with replace true only if the user asked to start over.\n\(Self.describe(existing))"
        }
        let plan = outline.makePlan(fileName: outline.title ?? defaultTitle())
        controller.setActivePlan(plan)
        return "The Guide panel now shows \(plan.sections.count) section(s) and \(plan.totalStepCount) step(s). Briefly tell the user they can follow along and jump between steps in the Guide panel (toolbar button).\n\(Self.describe(plan))"
    }

    private func updateProgress(step reference: String, status: String) -> String {
        guard let controller = controller(), let plan = controller.activePlan else {
            return "There is no guide in the Guide panel yet. Call \(Self.outlineToolName) first."
        }
        guard let step = plan.step(matching: reference) else {
            return "No single step matches \"\(reference)\". Use one of these ids or titles:\n\(Self.describe(plan))"
        }
        switch status {
        case "in_progress": controller.startStep(step.id)
        case "completed": controller.completeStep(step.id)
        case "not_started": controller.resetStep(step.id)
        default: return "Unknown status \"\(status)\". Use in_progress, completed or not_started."
        }
        guard let updated = controller.activePlan else { return "Updated." }
        var result = "Step \(step.id) \"\(step.title)\" is now \(status). \(updated.completedStepCount) of \(updated.totalStepCount) steps are done."
        if let next = updated.nextIncompleteStep(after: step.id) {
            result += " Next unfinished step: \(next.id) \"\(next.title)\"."
        } else if updated.completedStepCount == updated.totalStepCount {
            result += " Every step is done."
        }
        return result
    }

    /// Every step with its id and state, for the model to quote back.
    nonisolated static func describe(_ plan: WebsitePlan) -> String {
        plan.sections.map { section in
            let lines = section.steps.map { step in
                "  \(step.id) \(step.title) [\(label(plan.status(of: step)))]"
            }
            return "\(section.id). \(section.title)\n" + lines.joined(separator: "\n")
        }.joined(separator: "\n")
    }

    nonisolated static func label(_ status: WebsitePlanStepStatus) -> String {
        switch status {
        case .notStarted: "not started"
        case .inProgress: "in progress"
        case .completed: "completed"
        }
    }
}
