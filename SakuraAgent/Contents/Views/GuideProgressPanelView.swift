import SwiftUI

/// The Website Helper's slide-out: the guide as cards in three groups (in progress, upcoming,
/// completed), with an overall bar and one bar per section. Any card can be started or revisited,
/// and the current one can be finished with a single press; the chat window turns those presses
/// into a message so the assistant carries on from that step.
struct GuideProgressPanelView: View {
    let progressController: WebsitePlanProgressController
    /// Starts, resumes or revisits a step.
    let onStartStep: (WebsitePlanStep) -> Void
    /// Marks a step done and moves on.
    let onFinishStep: (WebsitePlanStep) -> Void

    var body: some View {
        if let plan = progressController.activePlan {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    overview(plan)
                    group(.inProgress, plan: plan)
                    group(.notStarted, plan: plan)
                    group(.completed, plan: plan)
                }
                .padding()
            }
        } else {
            ContentUnavailableView(
                appString("No guide yet"),
                systemImage: "list.bullet.clipboard",
                description: Text(appString("Attach a how-to guide and the assistant will lay it out here, step by step."))
            )
        }
    }

    // MARK: - Overview

    private func overview(_ plan: WebsitePlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(plan.fileName)
                .font(.headline)
                .lineLimit(2)
            ProgressView(value: plan.percentComplete)
                .accessibilityLabel(appString("Overall progress"))
            Text(appString("\(plan.completedStepCount) of \(plan.totalStepCount) steps done"))
                .font(.caption)
                .foregroundStyle(.secondary)
            if plan.sections.count > 1 {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(plan.sections) { section in
                        sectionRow(section)
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func sectionRow(_ section: WebsitePlanSection) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(section.title)
                    .font(.caption)
                    .lineLimit(1)
                Spacer()
                Text("\(section.completedStepCount)/\(section.steps.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: section.percentComplete)
                .controlSize(.small)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(section.title)
        .accessibilityValue(appString("\(section.completedStepCount) of \(section.steps.count) steps done"))
    }

    // MARK: - Groups and cards

    @ViewBuilder
    private func group(_ status: WebsitePlanStepStatus, plan: WebsitePlan) -> some View {
        let steps = plan.steps(with: status)
        if !steps.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text("\(groupTitle(status)) (\(steps.count))")
                } icon: {
                    Image(systemName: groupIcon(status))
                        .foregroundStyle(color(status))
                }
                .font(.subheadline.weight(.semibold))
                ForEach(steps) { step in
                    card(step, status: status, plan: plan)
                }
            }
        }
    }

    private func card(_ step: WebsitePlanStep, status: WebsitePlanStepStatus, plan: WebsitePlan) -> some View {
        let isCurrent = plan.currentStepID == step.id && status == .inProgress
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: cardIcon(status))
                .font(.title3)
                .foregroundStyle(color(status))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                if isCurrent {
                    Text(appString("Current step"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
                Text(step.title)
                    .fontWeight(.medium)
                    .fixedSize(horizontal: false, vertical: true)
                if let sectionTitle = plan.sectionTitle(containing: step.id), plan.sections.count > 1 {
                    Text(sectionTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                actions(for: step, status: status, isCurrent: isCurrent)
                    .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isCurrent ? Color.accentColor : Color.clear, lineWidth: 1.5)
        )
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func actions(for step: WebsitePlanStep, status: WebsitePlanStepStatus, isCurrent: Bool) -> some View {
        switch status {
        case .inProgress:
            HStack {
                Button(appString("Done, next step")) { onFinishStep(step) }
                    .buttonStyle(.borderedProminent)
                    .help(appString("Mark this step done and move on to the next one"))
                if !isCurrent {
                    Button(appString("Go to this step")) { onStartStep(step) }
                        .help(appString("Make this the step you are working on"))
                }
            }
            .controlSize(.small)
        case .notStarted:
            Button(appString("Start")) { onStartStep(step) }
                .controlSize(.small)
                .help(appString("Start this step now, even if it is not next"))
        case .completed:
            HStack {
                Label(appString("Done"), systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
                Button(appString("Revisit")) { onStartStep(step) }
                    .controlSize(.small)
                    .help(appString("Go back to this step and do it again"))
            }
        }
    }

    // MARK: - Styling

    private func groupTitle(_ status: WebsitePlanStepStatus) -> String {
        switch status {
        case .inProgress: appString("In Progress")
        case .notStarted: appString("Upcoming")
        case .completed: appString("Completed")
        }
    }

    private func groupIcon(_ status: WebsitePlanStepStatus) -> String {
        switch status {
        case .inProgress: "play.circle.fill"
        case .notStarted: "circle.dashed"
        case .completed: "checkmark.circle.fill"
        }
    }

    private func cardIcon(_ status: WebsitePlanStepStatus) -> String {
        switch status {
        case .inProgress: "play.circle.fill"
        case .notStarted: "circle"
        case .completed: "checkmark.circle.fill"
        }
    }

    private func color(_ status: WebsitePlanStepStatus) -> Color {
        switch status {
        case .inProgress: .accentColor
        case .notStarted: .secondary
        case .completed: .green
        }
    }
}
