import AppKit
import Testing
@testable import SakuraAgent

@MainActor
struct SafariPointerOverlayWindowControllerTests {
    @Test func panelIsClickThroughSoItNeverCapturesInput() {
        let controller = SafariPointerOverlayWindowController()
        #expect(controller.panel.ignoresMouseEvents)
    }

    @Test func panelIsBorderlessAndNonActivating() {
        let controller = SafariPointerOverlayWindowController()
        #expect(controller.panel.styleMask.contains(.borderless))
        #expect(controller.panel.styleMask.contains(.nonactivatingPanel))
    }

    @Test func panelFloatsAboveNormalWindowsAndIsTransparent() {
        let controller = SafariPointerOverlayWindowController()
        #expect(controller.panel.level == .floating)
        #expect(!controller.panel.isOpaque)
        #expect(controller.panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(controller.panel.collectionBehavior.contains(.fullScreenAuxiliary))
    }

    @Test func toggleVisibilityShowsThenHides() {
        let controller = SafariPointerOverlayWindowController()
        #expect(!controller.panel.isVisible)
        controller.show()
        #expect(controller.panel.isVisible)
        controller.hide()
        #expect(!controller.panel.isVisible)
    }

    @Test func updateWithNilFrameHidesTheOverlay() {
        let controller = SafariPointerOverlayWindowController()
        controller.show()
        controller.update(frame: nil, targets: [])
        #expect(!controller.panel.isVisible)
    }

    @Test func updateWithAFrameRepositionsThePanel() {
        let controller = SafariPointerOverlayWindowController()
        let frame = CGRect(x: 100, y: 200, width: 300, height: 400)
        controller.update(frame: frame, targets: [])
        #expect(controller.panel.frame == frame)
    }
}
