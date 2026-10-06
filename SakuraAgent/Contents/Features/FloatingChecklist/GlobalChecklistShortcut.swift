import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let toggleFloatingChecklist = Self("toggleFloatingChecklist")
}

/// Wraps the `KeyboardShortcuts` package (see `Docs/Decisions/Package-Choices.md`)
/// so the rest of the app never calls it directly (plan: "show/hide with a
/// global shortcut"). The user can re-bind `.toggleFloatingChecklist` via a
/// `KeyboardShortcuts.Recorder` in Settings — Phase 8.
@MainActor
struct GlobalChecklistShortcut {
    /// Call once at launch. `onToggle` is usually
    /// `FloatingChecklistPanelController.toggleVisibility`.
    static func register(onToggle: @escaping @MainActor () -> Void) {
        KeyboardShortcuts.onKeyUp(for: .toggleFloatingChecklist) {
            onToggle()
        }
    }
}
