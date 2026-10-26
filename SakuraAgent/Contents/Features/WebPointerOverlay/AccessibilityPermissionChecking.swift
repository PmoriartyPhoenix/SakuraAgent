import ApplicationServices

/// Thin seam over `AXIsProcessTrusted()` so `WebPointerOverlayController`'s
/// lazy-permission-gating logic is testable without a real Accessibility
/// grant — same "untested real OS check behind a tested logic layer" split
/// as `SpeechRecognitionEngine.requestAuthorization()`.
nonisolated protocol AccessibilityPermissionChecking: Sendable {
    func isTrusted() -> Bool
}

/// The real check. Deliberately calls `AXIsProcessTrusted()`, never
/// `AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt: true])` —
/// `WebPointerOverlayController` always routes an ungranted permission to
/// its own in-app prompt (which explains why, then sends the user to
/// System Settings) instead of the OS's unexplained one-time dialog, and
/// only ever calls this from an explicit user activation, never at launch.
nonisolated struct SystemAccessibilityPermissionChecker: AccessibilityPermissionChecking {
    func isTrusted() -> Bool {
        AXIsProcessTrusted()
    }
}
