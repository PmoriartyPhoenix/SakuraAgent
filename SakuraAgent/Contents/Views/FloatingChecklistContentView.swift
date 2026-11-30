import SwiftUI

/// The floating checklist's main content: grouped by plan section
/// (collapsible), tick boxes, an overall progress bar, and the current
/// step highlighted (plan: "Checklist layout: grouped by plan section...
/// collapsible sections, tick boxes, overall progress bar, current step
/// highlighted"). Hosted inside `FloatingChecklistPanelController`'s panel
/// via `NSHostingController`; not yet wired into any window-opening logic
/// (Phase 8's "opens automatically when a plan is loaded").
///
/// Hover is driven here with an async delay, matching Phase 3's pattern:
/// the view owns the timer, `ChecklistItemHoverGuidanceViewModel` owns the
/// testable state. Tapping a row — mouse click, keyboard activation, or a
/// VoiceOver accessibility action — pins the card open (plan: "provide
/// click-to-pin, keyboard focus, and VoiceOver equivalents").
struct FloatingChecklistContentView: View {
    let progressController: WebsitePlanProgressController
    let hoverViewModel: ChecklistItemHoverGuidanceViewModel
    /// Pre-fetched guidance keyed by step ID; the caller is responsible for
    /// calling `StepGuidanceGenerator` ahead of time (async generation
    /// doesn't belong inside a `View.body`).
    let guidanceByStepID: [String: ChecklistItemGuidance]
    var onOpenPage: ((WebsitePlanStep) -> Void)?
    var onLookThisUp: ((WebsitePlanStep) -> Void)?
    var onSuggestedPrompt: (WebsitePlanStep, String) -> Void = { _, _ in }

    @State private var collapsedSectionIDs: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let plan = progressController.activePlan {
            VStack(spacing: 0) {
                ProgressView(value: plan.percentComplete)
                    .padding(8)
                List {
                    ForEach(plan.sections) { section in
                        sectionView(section, plan: plan)
                    }
                }
            }
        } else {
            Text("No plan loaded")
                .foregroundStyle(.secondary)
                .padding()
        }
    }

    @ViewBuilder
    private func sectionView(_ section: WebsitePlanSection, plan: WebsitePlan) -> some View {
        let isCollapsed = collapsedSectionIDs.contains(section.id)
        Section {
            if !isCollapsed {
                ForEach(section.steps) { step in
                    stepRow(step, plan: plan)
                }
            }
        } header: {
            Button {
                toggleCollapsed(section.id)
            } label: {
                HStack {
                    Text(section.title)
                    Spacer()
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                }
            }
            .help(String(localized: "Show or hide this section's steps"))
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func stepRow(_ step: WebsitePlanStep, plan: WebsitePlan) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button {
                    progressController.setStepComplete(!step.isComplete, stepID: step.id)
                } label: {
                    Image(systemName: step.isComplete ? "checkmark.square.fill" : "square")
                }
                .help(String(localized: "Mark this step done or not done"))
                .buttonStyle(.plain)

                Text(step.title)
                    .fontWeight(plan.currentStepID == step.id ? .semibold : .regular)
                Spacer()
            }
            .contentShape(Rectangle())
            .onTapGesture { hoverViewModel.pin(itemID: step.id) }
            .accessibilityAction { hoverViewModel.pin(itemID: step.id) }
            .onHover { isHovering in
                if isHovering {
                    hoverViewModel.beginHover(itemID: step.id)
                    Task {
                        try? await Task.sleep(for: .milliseconds(400))
                        hoverViewModel.completeHoverIfStillPending(itemID: step.id)
                    }
                } else {
                    hoverViewModel.endHover(itemID: step.id)
                }
            }

            if hoverViewModel.revealedItemID == step.id, let guidance = guidanceByStepID[step.id] {
                ChecklistItemHoverGuidanceView(
                    guidance: guidance,
                    onOpenPage: onOpenPage.map { handler in { handler(step) } },
                    onLookThisUp: onLookThisUp.map { handler in { handler(step) } },
                    onSuggestedPrompt: { prompt in onSuggestedPrompt(step, prompt) }
                )
                .transition(reduceMotion ? .identity : .opacity)
            }
        }
    }

    private func toggleCollapsed(_ sectionID: String) {
        if collapsedSectionIDs.contains(sectionID) {
            collapsedSectionIDs.remove(sectionID)
        } else {
            collapsedSectionIDs.insert(sectionID)
        }
    }
}
