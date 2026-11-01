import AppKit
import SwiftUI

/// A borderless, click-through `NSPanel` drawing arrows/callouts directly
/// on top of Safari's window. Mirrors `FloatingChecklistPanelController`'s
/// hand-rolled `NSPanel` configuration (no ready-made package fits this
/// either), but click-through (`ignoresMouseEvents`) since this overlay
/// must never capture input — it only shows guidance.
@MainActor
final class SafariPointerOverlayWindowController {
    let panel: NSPanel

    init() {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.panel = panel
    }

    func show() {
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    /// Repositions the overlay to exactly cover Safari's window (`frame`,
    /// already in AppKit/Cocoa screen coordinates — conversion from the
    /// Accessibility API's own top-left-origin coordinates happens in
    /// `SafariAccessibilityOverlayDriver`, not here, so this controller
    /// stays plain AppKit like every other window controller in this
    /// app) and replaces its content with the given targets. A `nil` frame
    /// hides the overlay instead, since there's nowhere sensible to draw it.
    func update(frame: CGRect?, targets: [(PagePointerTarget, CGPoint?)]) {
        guard let frame else {
            hide()
            return
        }
        let localTargets = targets.map { target, screenPoint -> (PagePointerTarget, CGPoint?) in
            guard let screenPoint else { return (target, nil) }
            return (target, CGPoint(x: screenPoint.x - frame.minX, y: screenPoint.y - frame.minY))
        }
        // Assigning `contentViewController` resizes the window to the
        // hosted view's intrinsic/fitting size — setting it before
        // `setFrame` so the explicit frame below is the one that sticks,
        // not whatever size a flexible `GeometryReader`-based SwiftUI view
        // happens to report.
        panel.contentViewController = NSHostingController(rootView: PagePointerOverlayView(targets: localTargets))
        panel.setFrame(frame, display: true)
    }
}
