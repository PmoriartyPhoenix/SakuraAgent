import AppKit
import Observation

/// Drives the Website Helper / General Helper "page pointer" overlay end
/// to end: lazy Accessibility-permission gating (never requested until the
/// user explicitly activates it — and, once activated without it granted,
/// shown this app's own explanatory prompt rather than silently failing or
/// relying on the OS's unexplained one-time dialog) and cross-site
/// navigation confirmation (navigating within the site Safari's frontmost
/// window already shows proceeds immediately; anything else waits for an
/// explicit user accept/deny).
@MainActor
@Observable
final class WebPointerOverlayController {
    private(set) var state: WebPointerOverlayState = .inactive
    private(set) var pendingNavigation: PendingSafariNavigation?
    private(set) var targets: [PagePointerTarget] = []
    /// Set whenever Safe Browsing blocks a navigation that otherwise
    /// would have proceeded (same-site auto-navigate or a confirmed
    /// pending one) — `MainChatWindowView` surfaces this as an alert,
    /// same pattern as `pendingNavigation`.
    private(set) var blockedNavigationWarning: String?

    private let permissionChecker: any AccessibilityPermissionChecking
    private let driver: any SafariOverlayDriving
    private let safeBrowsingChecker: SafeBrowsingChecker
    private let openAccessibilitySettingsAction: @MainActor () -> Void

    /// `driver` has no default — unlike `permissionChecker` (a plain,
    /// non-isolated struct), `SafariAccessibilityOverlayDriver` is itself
    /// `@MainActor`, and a default argument expression that constructs a
    /// main-actor-isolated value doesn't type-check from this initializer's
    /// own default-argument context. Every real call site passes one
    /// explicitly instead (same reasoning `VoiceInputCoordinator` already
    /// applies to its own real, MainActor-isolated `engine` dependency).
    init(
        permissionChecker: any AccessibilityPermissionChecking = SystemAccessibilityPermissionChecker(),
        driver: any SafariOverlayDriving,
        safeBrowsingChecker: SafeBrowsingChecker = SafeBrowsingChecker(),
        openAccessibilitySettingsAction: @escaping @MainActor () -> Void = WebPointerOverlayController.openSystemAccessibilitySettings
    ) {
        self.permissionChecker = permissionChecker
        self.driver = driver
        self.safeBrowsingChecker = safeBrowsingChecker
        self.openAccessibilitySettingsAction = openAccessibilitySettingsAction
    }

    var isActive: Bool { state == .active }

    /// The overlay's one and only entry point into requesting
    /// Accessibility — call this **only** from an explicit user action (an
    /// activation button), never at launch, mode switch, or any other
    /// automatic trigger. If not yet trusted, this shows the in-app
    /// permission prompt instead of the overlay; it never triggers the
    /// OS's own Accessibility dialog itself.
    func activate() {
        guard permissionChecker.isTrusted() else {
            state = .needsAccessibilityPermission
            return
        }
        state = .active
        driver.show(targets: targets)
    }

    func deactivate() {
        state = .inactive
        pendingNavigation = nil
        blockedNavigationWarning = nil
        driver.hide()
    }

    /// Call when the user dismisses the permission prompt instead of going
    /// to System Settings.
    func cancelPermissionPrompt() {
        guard state == .needsAccessibilityPermission else { return }
        state = .inactive
    }

    func openAccessibilitySettings() {
        openAccessibilitySettingsAction()
    }

    /// Call after the user returns from System Settings, to try again.
    func recheckPermissionAndActivateIfGranted() {
        guard state == .needsAccessibilityPermission else { return }
        activate()
    }

    /// Replaces the current set of pointer targets and, if already active,
    /// re-renders the overlay immediately.
    func setTargets(_ targets: [PagePointerTarget]) {
        self.targets = targets
        guard state == .active else { return }
        driver.show(targets: targets)
    }

    /// The model's requested navigation: the same host as whatever
    /// Safari's frontmost window already shows proceeds immediately (just
    /// continuing on the site the user is already looking at, after a
    /// Safe Browsing check); anything else waits on
    /// `confirmPendingNavigation()`/`denyPendingNavigation()`. Returns
    /// whether it navigated immediately.
    @discardableResult
    func requestNavigation(to url: URL, reason: String) async -> Bool {
        guard let requestedHost = url.host?.lowercased(), !requestedHost.isEmpty else {
            pendingNavigation = PendingSafariNavigation(url: url, reason: reason)
            return false
        }
        guard let currentHost = driver.currentSafariHost()?.lowercased(), currentHost == requestedHost else {
            pendingNavigation = PendingSafariNavigation(url: url, reason: reason)
            return false
        }
        if case .unsafe(let threatTypes) = await safeBrowsingChecker.check(url) {
            blockedNavigationWarning = Self.blockedWarningMessage(threatTypes: threatTypes)
            return false
        }
        driver.openInSafari(url)
        return true
    }

    func confirmPendingNavigation() async {
        guard let pendingNavigation else { return }
        if case .unsafe(let threatTypes) = await safeBrowsingChecker.check(pendingNavigation.url) {
            blockedNavigationWarning = Self.blockedWarningMessage(threatTypes: threatTypes)
            self.pendingNavigation = nil
            return
        }
        driver.openInSafari(pendingNavigation.url)
        self.pendingNavigation = nil
    }

    func dismissBlockedNavigationWarning() {
        blockedNavigationWarning = nil
    }

    private static func blockedWarningMessage(threatTypes: [String]) -> String {
        String(localized: "Google Safe Browsing flagged this page (\(threatTypes.joined(separator: ", "))), so it wasn't opened.")
    }

    func denyPendingNavigation() {
        pendingNavigation = nil
    }

    private static func openSystemAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }
}
