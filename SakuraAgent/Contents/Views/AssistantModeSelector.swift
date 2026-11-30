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
    /// Custom modes don't fit the `selectedMode`/`isAutoModeEnabled`
    /// bindings above (those two only ever represent a built-in mode or
    /// Auto) — selecting one calls `onSelectCustomMode` directly instead,
    /// the same "bypasses this view's binding" shape `ChatRuntimeCoordinator.handleInputTextChanged`
    /// already uses for Auto-detected mode switches.
    var customModes: [CustomModeDefinition] = []
    var selectedCustomModeID: UUID? = nil
    var onSelectCustomMode: (UUID) -> Void = { _ in }

    private enum Option: Hashable {
        case auto
        case specific(AssistantMode)
        case custom(UUID)
    }

    private var selection: Binding<Option> {
        Binding(
            get: {
                if let selectedCustomModeID { return .custom(selectedCustomModeID) }
                return isAutoModeEnabled ? .auto : .specific(selectedMode)
            },
            set: { newValue in
                switch newValue {
                case .auto:
                    isAutoModeEnabled = true
                case .specific(let mode):
                    isAutoModeEnabled = false
                    selectedMode = mode
                case .custom(let id):
                    onSelectCustomMode(id)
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
            ForEach(customModes) { mode in
                Text(mode.title).tag(Option.custom(mode.id))
            }
        }
        .pickerStyle(.menu)
        .help(String(localized: "Choose how the assistant helps, or let it pick automatically"))
    }
}
