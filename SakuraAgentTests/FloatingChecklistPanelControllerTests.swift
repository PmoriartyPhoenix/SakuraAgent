import Testing
import AppKit
@testable import SakuraAgent

@MainActor
struct FloatingChecklistPanelControllerTests {
    @Test func panelFloatsAboveNormalWindows() {
        let controller = FloatingChecklistPanelController()
        #expect(controller.panel.level == .floating)
    }

    @Test func panelNeverHidesWhenDeactivated() {
        let controller = FloatingChecklistPanelController()
        #expect(controller.panel.hidesOnDeactivate == false)
    }

    @Test func panelJoinsAllSpacesAndFullScreenAuxiliary() {
        let controller = FloatingChecklistPanelController()
        #expect(controller.panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(controller.panel.collectionBehavior.contains(.fullScreenAuxiliary))
    }

    @Test func panelIsNonActivatingSoClickingDoesNotStealFocus() {
        let controller = FloatingChecklistPanelController()
        #expect(controller.panel.styleMask.contains(.nonactivatingPanel))
        #expect(controller.panel.becomesKeyOnlyIfNeeded)
    }

    @Test func toggleVisibilityShowsThenHides() {
        let controller = FloatingChecklistPanelController()
        #expect(!controller.panel.isVisible)

        controller.toggleVisibility()
        #expect(controller.panel.isVisible)

        controller.toggleVisibility()
        #expect(!controller.panel.isVisible)
    }
}
