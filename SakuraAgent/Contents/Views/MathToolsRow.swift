import SwiftUI

/// Settings' read-only status row for whether `sympy` is importable —
/// Ensemble's equation-solving path needs it, pure arithmetic doesn't. The
/// actual install offer lives on the splash screen's non-blocking startup
/// check (`StartupCoordinator`), not here — this row is informational only.
struct MathToolsRow: View {
    @State private var isChecking = true
    @State private var isSympyAvailable = false

    var body: some View {
        LabeledContent(String(localized: "Equation solving (sympy)")) {
            if isChecking {
                ProgressView()
                    .controlSize(.small)
            } else if isSympyAvailable {
                Label {
                    Text(String(localized: "Available"))
                        .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            } else {
                Text(String(localized: "Not installed — offered at next launch"))
                    .foregroundStyle(.secondary)
            }
        }
        .task {
            isSympyAvailable = await SympyAvailabilityChecker().isSympyAvailable()
            isChecking = false
        }
    }
}
