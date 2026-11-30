import SwiftUI

/// Selectable list of previously uploaded plans: file name, import date,
/// percent complete (plan: "`WebsitePlanHistoryView`"). Picking a row calls
/// `onSelect`; the Delete swipe action calls `onDelete`. Not yet hosted in
/// a main window (Phase 8); built and tested standalone, same "ready but
/// not yet hosted" pattern as Phase 2/3's not-yet-wired pieces.
struct WebsitePlanHistoryView: View {
    let plans: [WebsitePlan]
    let onSelect: (WebsitePlan) -> Void
    let onDelete: (WebsitePlan) -> Void

    var body: some View {
        List {
            ForEach(plans) { plan in
                Button {
                    onSelect(plan)
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(plan.fileName)
                            Text(plan.importDate, style: .date)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(percentCompleteText(for: plan))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .help(String(localized: "Make this the active plan"))
                .buttonStyle(.plain)
                .swipeActions {
                    Button(role: .destructive) {
                        onDelete(plan)
                    } label: {
                        Label(String(localized: "Delete"), systemImage: "trash")
                    }
                    .help(String(localized: "Remove this plan from history"))
                }
            }
        }
    }

    private func percentCompleteText(for plan: WebsitePlan) -> String {
        "\(Int((plan.percentComplete * 100).rounded()))%"
    }
}
