import SwiftUI

/// Mode dropdown: Auto / Website Helper / Homework Helper / General
/// Helper. "Auto" and a concrete mode are mutually exclusive, so the
/// picker's `selection` is a single `Option` value computed from the two
/// bindings rather than picked straight off either one — selecting "Auto"
/// turns `isAutoModeEnabled` on without touching `selectedMode` (which
/// keeps tracking whichever concrete mode is actually active, including
/// while Auto is detecting one); selecting a named mode turns Auto back
/// off and pins that mode.
struct AssistantModeSelector: View {
    @Binding var selectedMode: AssistantMode
    @Binding var isAutoModeEnabled: Bool

    private enum Option: Hashable {
        case auto
        case specific(AssistantMode)
    }

    private var selection: Binding<Option> {
        Binding(
            get: { isAutoModeEnabled ? .auto : .specific(selectedMode) },
            set: { newValue in
                switch newValue {
                case .auto:
                    isAutoModeEnabled = true
                case .specific(let mode):
                    isAutoModeEnabled = false
                    selectedMode = mode
                }
            }
        )
    }

    var body: some View {
        Picker(String(localized: "Mode"), selection: selection) {
            Text(String(localized: "Auto")).tag(Option.auto)
            ForEach(AssistantMode.allCases) { mode in
                Text(mode.displayName).tag(Option.specific(mode))
            }
        }
        .pickerStyle(.menu)
    }
}
