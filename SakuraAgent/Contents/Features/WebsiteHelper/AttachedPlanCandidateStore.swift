import Foundation
import Observation

/// Bridges a document attached via the chat's general paperclip button
/// (`DocumentAttachmentSanitizer`) into the structured Website Helper
/// plan-import pipeline when the model — not a hardcoded heuristic —
/// decides the document reads as a checklist of steps to work through,
/// rather than just reference material.
///
/// `MainChatWindowView.handleDocumentAttachmentImport` records the raw
/// (unsanitized) file text here as `latestAttachment` whenever a document
/// is attached. `PlanDocumentToolSource` reads it when the model calls
/// `import_attached_document_as_plan`, parses it through the same
/// `MarkdownPlanImporter` the manual "Upload Plan" button already uses —
/// structural checkbox/heading parsing only, never free-form
/// interpretation of the document's content — and publishes the result as
/// `importedPlan` for `MainChatWindowView` to apply to
/// `WebsitePlanProgressController`. Kept as its own type, separate from
/// `ChatRuntimeCoordinator`, so the coordinator doesn't need a direct
/// reference to `WebsitePlanProgressController`, which `ContentView`
/// already owns.
nonisolated struct AttachedDocument: Equatable, Sendable {
    let fileName: String
    let text: String
}

/// Wraps a successfully imported plan with a fresh identity each time, so
/// `MainChatWindowView`'s `.onChange(of:)` fires even if the model imports
/// the same file twice in a row.
nonisolated struct ImportedPlanEvent: Identifiable, Equatable, Sendable {
    let id = UUID()
    let plan: WebsitePlan
}

@MainActor
@Observable
final class AttachedPlanCandidateStore {
    private(set) var latestAttachment: AttachedDocument?
    private(set) var importedPlanEvent: ImportedPlanEvent?

    func setLatestAttachment(fileName: String, text: String) {
        latestAttachment = AttachedDocument(fileName: fileName, text: text)
    }

    func clearLatestAttachment() {
        latestAttachment = nil
    }

    /// Called by `PlanDocumentToolSource` after a successful import.
    func publish(importedPlan: WebsitePlan) {
        importedPlanEvent = ImportedPlanEvent(plan: importedPlan)
    }

    /// Called by `MainChatWindowView` once it's applied the plan to
    /// `WebsitePlanProgressController`, so the same event doesn't get
    /// re-applied on the next unrelated view update.
    func consumeImportedPlanEvent() -> WebsitePlan? {
        defer { importedPlanEvent = nil }
        return importedPlanEvent?.plan
    }
}
