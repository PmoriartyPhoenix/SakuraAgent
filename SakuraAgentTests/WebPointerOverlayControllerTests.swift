import Foundation
import Testing
@testable import SakuraAgent

/// `@unchecked Sendable`, not `@MainActor`: `AccessibilityPermissionChecking`
/// is a `nonisolated` protocol, and every test here only ever touches this
/// from the single `@MainActor` test struct anyway.
private final class FakeAccessibilityPermissionChecker: AccessibilityPermissionChecking, @unchecked Sendable {
    var isTrustedResult: Bool
    init(isTrustedResult: Bool) { self.isTrustedResult = isTrustedResult }
    func isTrusted() -> Bool { isTrustedResult }
}

@MainActor
private final class FakeSafariOverlayDriver: SafariOverlayDriving {
    private(set) var shownTargets: [PagePointerTarget]?
    private(set) var didHide = false
    private(set) var openedURLs: [URL] = []
    var currentSafariHostResult: String?

    func show(targets: [PagePointerTarget]) {
        shownTargets = targets
        didHide = false
    }

    func hide() {
        didHide = true
        shownTargets = nil
    }

    func currentSafariHost() -> String? { currentSafariHostResult }

    func openInSafari(_ url: URL) {
        openedURLs.append(url)
    }
}

@MainActor
struct WebPointerOverlayControllerTests {
    private func makeController(
        isTrusted: Bool = true,
        currentSafariHost: String? = nil
    ) -> (WebPointerOverlayController, FakeSafariOverlayDriver) {
        let driver = FakeSafariOverlayDriver()
        driver.currentSafariHostResult = currentSafariHost
        let controller = WebPointerOverlayController(
            permissionChecker: FakeAccessibilityPermissionChecker(isTrustedResult: isTrusted),
            driver: driver,
            openAccessibilitySettingsAction: {}
        )
        return (controller, driver)
    }

    @Test func activateWithoutPermissionShowsPromptInsteadOfOverlay() {
        let (controller, driver) = makeController(isTrusted: false)
        controller.activate()
        #expect(controller.state == .needsAccessibilityPermission)
        #expect(driver.shownTargets == nil)
    }

    @Test func activateWithPermissionShowsOverlay() {
        let (controller, driver) = makeController(isTrusted: true)
        controller.activate()
        #expect(controller.state == .active)
        #expect(driver.shownTargets != nil)
    }

    @Test func deactivateHidesOverlayAndClearsPendingNavigation() async {
        let (controller, driver) = makeController(isTrusted: true)
        controller.activate()
        _ = await controller.requestNavigation(to: URL(string: "https://example.com")!, reason: "test")
        controller.deactivate()
        #expect(controller.state == .inactive)
        #expect(controller.pendingNavigation == nil)
        #expect(driver.didHide)
    }

    @Test func cancelPermissionPromptReturnsToInactiveWithoutActivating() {
        let (controller, driver) = makeController(isTrusted: false)
        controller.activate()
        controller.cancelPermissionPrompt()
        #expect(controller.state == .inactive)
        #expect(driver.shownTargets == nil)
    }

    @Test func recheckPermissionActivatesOnceGranted() {
        let driver = FakeSafariOverlayDriver()
        let checker = FakeAccessibilityPermissionChecker(isTrustedResult: false)
        let controller = WebPointerOverlayController(permissionChecker: checker, driver: driver, openAccessibilitySettingsAction: {})
        controller.activate()
        #expect(controller.state == .needsAccessibilityPermission)

        checker.isTrustedResult = true
        controller.recheckPermissionAndActivateIfGranted()
        #expect(controller.state == .active)
        #expect(driver.shownTargets != nil)
    }

    @Test func recheckPermissionIsANoOpOutsidePermissionPromptState() {
        let (controller, driver) = makeController(isTrusted: true)
        controller.recheckPermissionAndActivateIfGranted()
        #expect(controller.state == .inactive)
        #expect(driver.shownTargets == nil)
    }

    @Test func setTargetsUpdatesOverlayOnlyWhileActive() {
        let (controller, driver) = makeController(isTrusted: true)
        let targets = [PagePointerTarget(elementDescription: "the Publish button", label: "Click here")]

        controller.setTargets(targets)
        #expect(driver.shownTargets == nil) // not active yet

        controller.activate()
        controller.setTargets(targets)
        #expect(driver.shownTargets?.count == 1)
        #expect(controller.targets == targets)
    }

    @Test func navigatingToSameHostAsCurrentSafariPageProceedsImmediately() async {
        let (controller, driver) = makeController(isTrusted: true, currentSafariHost: "example.com")
        let navigated = await controller.requestNavigation(to: URL(string: "https://example.com/page2")!, reason: "continue the task")
        #expect(navigated)
        #expect(controller.pendingNavigation == nil)
        #expect(driver.openedURLs == [URL(string: "https://example.com/page2")!])
    }

    @Test func navigatingToSameHostIsCaseInsensitive() async {
        let (controller, driver) = makeController(isTrusted: true, currentSafariHost: "Example.com")
        let navigated = await controller.requestNavigation(to: URL(string: "https://EXAMPLE.COM/page2")!, reason: "continue")
        #expect(navigated)
        #expect(driver.openedURLs.count == 1)
    }

    @Test func navigatingToADifferentHostWaitsForConfirmation() async {
        let (controller, driver) = makeController(isTrusted: true, currentSafariHost: "example.com")
        let navigated = await controller.requestNavigation(to: URL(string: "https://other-site.com")!, reason: "let's check this instead")
        #expect(!navigated)
        #expect(controller.pendingNavigation?.url == URL(string: "https://other-site.com")!)
        #expect(driver.openedURLs.isEmpty)
    }

    @Test func navigatingWhenSafariHasNoCurrentHostWaitsForConfirmation() async {
        let (controller, driver) = makeController(isTrusted: true, currentSafariHost: nil)
        let navigated = await controller.requestNavigation(to: URL(string: "https://example.com")!, reason: "open this")
        #expect(!navigated)
        #expect(controller.pendingNavigation != nil)
        #expect(driver.openedURLs.isEmpty)
    }

    @Test func confirmingPendingNavigationOpensItAndClearsIt() async {
        let (controller, driver) = makeController(isTrusted: true, currentSafariHost: "example.com")
        _ = await controller.requestNavigation(to: URL(string: "https://other-site.com")!, reason: "test")
        await controller.confirmPendingNavigation()
        #expect(controller.pendingNavigation == nil)
        #expect(driver.openedURLs == [URL(string: "https://other-site.com")!])
    }

    @Test func denyingPendingNavigationNeverOpensIt() async {
        let (controller, driver) = makeController(isTrusted: true, currentSafariHost: "example.com")
        _ = await controller.requestNavigation(to: URL(string: "https://other-site.com")!, reason: "test")
        controller.denyPendingNavigation()
        #expect(controller.pendingNavigation == nil)
        #expect(driver.openedURLs.isEmpty)
    }

    @Test func openAccessibilitySettingsCallsTheInjectedAction() {
        var called = false
        let controller = WebPointerOverlayController(
            permissionChecker: FakeAccessibilityPermissionChecker(isTrustedResult: false),
            driver: FakeSafariOverlayDriver(),
            openAccessibilitySettingsAction: { called = true }
        )
        controller.openAccessibilitySettings()
        #expect(called)
    }
}
