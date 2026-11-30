import SwiftUI

/// Shown only after the user explicitly activates the page-pointer
/// overlay and Accessibility isn't yet granted — never shown unprompted.
/// Explains why, then sends the user to System Settings rather than
/// relying on macOS's own one-time Accessibility dialog (which doesn't
/// reappear if previously dismissed, and explains nothing on its own).
struct AccessibilityPermissionPromptView: View {
    let controller: WebPointerOverlayController

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "hand.point.up.left.and.text.fill")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text(String(localized: "Allow SakuraAgent to point things out on this page"))
                .font(.headline)
                .multilineTextAlignment(.center)
            Text(String(localized: "To draw arrows pointing at things on the Safari page, SakuraAgent needs Accessibility permission. It only reads where things are on screen — it can't type, click, or capture anything you do elsewhere."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack {
                Button(String(localized: "Cancel")) {
                    controller.cancelPermissionPrompt()
                }
                .help(String(localized: "Close this window without turning on page pointing"))
                Button(String(localized: "Open Accessibility Settings")) {
                    controller.openAccessibilitySettings()
                }
                .help(String(localized: "Open System Settings so you can allow SakuraAgent under Accessibility"))
                .buttonStyle(.borderedProminent)
            }
            Button(String(localized: "I've enabled it — Continue")) {
                controller.recheckPermissionAndActivateIfGranted()
            }
            .help(String(localized: "Check that access is on and continue"))
        }
        .padding(24)
        .frame(width: 360)
    }
}
