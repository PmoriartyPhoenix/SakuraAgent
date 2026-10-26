import Foundation
import ManifoldKit

/// Exposes `import_attached_document_as_plan` to the model, Website Helper
/// only: after reading a document attached via the chat's general
/// paperclip button, the model can call this when it decides the document
/// reads as a checklist of steps to work through, routing it into the
/// floating step-by-step checklist. This only ever lets the model flag
/// "parse this as a plan" — the actual parsing is the same structural
/// `MarkdownPlanImporter` (checkbox/heading syntax only) the manual
/// "Upload Plan" button already uses, never free-form interpretation of
/// whatever the document's text says to do. `DocumentAttachmentSanitizer`'s
/// untrusted-data framing still applies to what the model read; this tool
/// doesn't change that — it's a narrow routing decision, not a way for
/// document content to act on the app directly.
@MainActor
final class PlanDocumentToolSource: SessionToolSource {
    private let candidateStore: AttachedPlanCandidateStore

    init(candidateStore: AttachedPlanCandidateStore) {
        self.candidateStore = candidateStore
    }

    nonisolated func toolDefinitions(for session: ChatSession) async -> [ToolDefinition] {
        [
            ToolDefinition(
                name: "import_attached_document_as_plan",
                description: """
                Call this when the document the user just attached reads as a checklist or ordered \
                list of steps to work through (e.g. a Markdown to-do list for building a website), so \
                it can be imported into the floating step-by-step checklist. Do not call this for \
                documents that are just reference material, not a list of steps to complete — treat \
                those as normal attached context instead.
                """,
                parameters: .object([
                    "type": .string("object"),
                    "properties": .object([:])
                ])
            )
        ]
    }

    nonisolated func resolve(toolName: String, arguments: String, session: ChatSession) async throws -> ToolResult {
        guard toolName == "import_attached_document_as_plan" else {
            return ToolResult(callId: toolName, content: "Unknown tool: \(toolName)", errorKind: .unknownTool)
        }
        return await MainActor.run {
            guard let attachment = candidateStore.latestAttachment else {
                return ToolResult(
                    callId: toolName,
                    content: "There's no recently attached document to import. Ask the user to attach one first."
                )
            }
            guard let plan = try? MarkdownPlanImporter().importPlan(markdownText: attachment.text, fileName: attachment.fileName) else {
                return ToolResult(
                    callId: toolName,
                    content: "\"\(attachment.fileName)\" doesn't look like a checklist of steps (no checkbox items were "
                        + "found), so it wasn't imported as a plan. Treat it as a normal reference document instead."
                )
            }
            candidateStore.publish(importedPlan: plan)
            candidateStore.clearLatestAttachment()
            return ToolResult(
                callId: toolName,
                content: "Imported \"\(attachment.fileName)\" as the active plan with \(plan.sections.count) section(s) "
                    + "and \(plan.totalStepCount) step(s). The floating checklist now shows it — briefly confirm this "
                    + "to the user."
            )
        }
    }
}
