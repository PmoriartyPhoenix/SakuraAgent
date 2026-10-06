import SwiftUI

/// Mode dropdown: Website Helper / Homework Helper / General Helper.
/// Switching modes is expected to start or tag a new conversation once
/// Phase 8's chat view exists; this view only owns the selection itself —
/// same "ready but not yet hosted in a main window" pattern as Phase 2's
/// model picker.
struct AssistantModeSelector: View {
    @Binding var selectedMode: AssistantMode

    var body: some View {
        Picker(String(localized: "Mode"), selection: $selectedMode) {
            ForEach(AssistantMode.allCases) { mode in
                Text(mode.displayName).tag(mode)
            }
        }
        .pickerStyle(.menu)
    }
}
