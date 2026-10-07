import SwiftUI

/// Thin wrapper that generates step guidance progressively (each card is
/// ready as soon as `StepGuidanceGenerator` returns it, not all-or-nothing)
/// and feeds it to `FloatingChecklistContentView`. Hosted once per
/// plan/session via `FloatingChecklistPanelController.setContent` — this
/// view's own `@State` reacts to further plan changes on its own via
/// `.task(id:)`, so the host doesn't need to keep replacing it.
struct FloatingChecklistHostView: View {
    let progressController: WebsitePlanProgressController
    let hoverViewModel: ChecklistItemHoverGuidanceViewModel
    let guidanceGenerator: StepGuidanceGenerator
    let language: () -> SupportedLanguage
    var onSuggestedPrompt: (WebsitePlanStep, String) -> Void = { _, _ in }

    @State private var guidanceByStepID: [String: ChecklistItemGuidance] = [:]

    var body: some View {
        FloatingChecklistContentView(
            progressController: progressController,
            hoverViewModel: hoverViewModel,
            guidanceByStepID: guidanceByStepID,
            onSuggestedPrompt: onSuggestedPrompt
        )
        .task(id: progressController.activePlan?.id) {
            await generateGuidanceForActivePlan()
        }
    }

    private func generateGuidanceForActivePlan() async {
        guard let plan = progressController.activePlan else { return }
        guidanceByStepID = [:]
        for section in plan.sections {
            for step in section.steps {
                guard !Task.isCancelled else { return }
                let guidance = await guidanceGenerator.guidance(
                    for: step,
                    sectionTitle: section.title,
                    planID: plan.id,
                    language: language()
                )
                guidanceByStepID[step.id] = guidance
            }
        }
    }
}
