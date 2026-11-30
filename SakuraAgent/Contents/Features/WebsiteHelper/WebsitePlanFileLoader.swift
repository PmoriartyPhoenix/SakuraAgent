import Foundation

/// Why a file could not be used as a Website Helper plan. Each case has a message that tells
/// the user what to change, so choosing a plan never fails silently.
nonisolated enum WebsitePlanFileError: Error, Equatable {
    /// The file could not be opened or has no readable text.
    case unreadable
    case empty
    /// No `#` heading to start a section.
    case noHeadings
    /// Headings exist, but no `- [ ]` checklist items under them.
    case noSteps

    var message: String {
        switch self {
        case .unreadable:
            String(localized: "Couldn't read text from that file. Use a text or Markdown file.")
        case .empty:
            String(localized: "That file is empty.")
        case .noHeadings:
            String(localized: "That file has no headings, so it can't be used as a plan. Start each section with a # heading and list its steps as - [ ] items.")
        case .noSteps:
            String(localized: "That file has no checklist steps, so it can't be used as a plan. List the steps as - [ ] items under each heading.")
        }
    }
}

/// Turns a picked or attached file into a `WebsitePlan` for the floating checklist. Reads the
/// text the same way document attachments are read (any text encoding, plus Word/PDF/RTF…),
/// then parses it with the structural `MarkdownPlanImporter`; a plan needs at least one heading
/// and at least one checklist step.
nonisolated struct WebsitePlanFileLoader {
    private let reader: AttachedDocumentTextReader

    init(reader: AttachedDocumentTextReader = AttachedDocumentTextReader()) {
        self.reader = reader
    }

    /// The caller must already hold security-scoped access to `url`.
    func loadPlan(from url: URL) -> Result<WebsitePlan, WebsitePlanFileError> {
        guard let text = reader.readText(from: url) else { return .failure(.unreadable) }
        return loadPlan(fromText: text, fileName: url.lastPathComponent)
    }

    func loadPlan(fromText text: String, fileName: String) -> Result<WebsitePlan, WebsitePlanFileError> {
        do {
            let plan = try MarkdownPlanImporter().importPlan(markdownText: text, fileName: fileName)
            return plan.totalStepCount > 0 ? .success(plan) : .failure(.noSteps)
        } catch MarkdownPlanImportError.emptyDocument {
            return .failure(.empty)
        } catch MarkdownPlanImportError.noSections {
            return .failure(.noHeadings)
        } catch {
            return .failure(.unreadable)
        }
    }
}
