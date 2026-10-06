import Foundation
import Markdown
import CryptoKit

/// Thrown when an uploaded `.md` plan can't be turned into a `WebsitePlan`
/// (plan: "handles malformed or empty files with a clear error").
nonisolated enum MarkdownPlanImportError: Error, Equatable {
    /// The file had no content at all.
    case emptyDocument
    /// The file parsed, but no heading was found to anchor a section —
    /// nothing to show in the checklist.
    case noSections
}

/// Parses an uploaded `.md` plan into a `WebsitePlan`: each heading starts a
/// new `WebsitePlanSection`, and every GFM task-list item found anywhere
/// under it (including nested sublists) becomes a `WebsitePlanStep` (plan:
/// "parses headings and task-list items into `WebsitePlanStep` models").
/// Uses `swift-markdown`'s `Document`/`Markup` tree per
/// `Docs/Decisions/Package-Choices.md`.
nonisolated struct MarkdownPlanImporter {
    func importPlan(markdownText: String, fileName: String, importDate: Date = Date()) throws -> WebsitePlan {
        guard !markdownText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MarkdownPlanImportError.emptyDocument
        }

        let document = Document(parsing: markdownText)
        var sections: [WebsitePlanSection] = []
        var currentSectionTitle: String?
        var currentSteps: [WebsitePlanStep] = []
        var stepIndex = 0
        var sectionIndex = 0

        func flushSection() {
            guard let title = currentSectionTitle else { return }
            sections.append(WebsitePlanSection(id: "section-\(sectionIndex)", title: title, steps: currentSteps))
            sectionIndex += 1
            currentSteps = []
        }

        // Depth-first walk so task-list items inside nested sublists are
        // still found, in document order, under whichever heading they
        // appeared after.
        func collectSteps(in markup: Markup) {
            for child in markup.children {
                if let listItem = child as? ListItem {
                    if let checkbox = listItem.checkbox {
                        currentSteps.append(WebsitePlanStep(
                            id: "step-\(stepIndex)",
                            title: plainText(of: listItem),
                            isComplete: checkbox == .checked
                        ))
                        stepIndex += 1
                    }
                    collectSteps(in: listItem)
                } else {
                    collectSteps(in: child)
                }
            }
        }

        for topLevelNode in document.children {
            if let heading = topLevelNode as? Heading {
                flushSection()
                currentSectionTitle = heading.plainText
            } else {
                collectSteps(in: topLevelNode)
            }
        }
        flushSection()

        guard !sections.isEmpty else {
            throw MarkdownPlanImportError.noSections
        }

        let plan = WebsitePlan(
            id: Self.makeStablePlanID(markdownText: markdownText, importDate: importDate),
            fileName: fileName,
            importDate: importDate,
            sections: sections,
            currentStepID: sections.first?.steps.first?.id
        )
        return plan
    }

    /// A list item's own text lives in a child `Paragraph` (block-level
    /// content), not directly on the item, so its plain text is pulled from
    /// there rather than from the `ListItem` itself.
    private func plainText(of listItem: ListItem) -> String {
        listItem.children
            .compactMap { ($0 as? Paragraph)?.plainText }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Hashes the file's content together with the import date/time (plan:
    /// "a hash of the imported file's content plus import date") so
    /// re-importing the same file later is tracked as a distinct history
    /// entry rather than silently merged. Uses `CryptoKit` (built into
    /// macOS) rather than `Hasher`, whose output is randomized per process
    /// launch and so isn't stable across relaunches.
    static func makeStablePlanID(markdownText: String, importDate: Date) -> String {
        let combined = "\(markdownText)|\(importDate.timeIntervalSinceReferenceDate)"
        let digest = SHA256.hash(data: Data(combined.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
