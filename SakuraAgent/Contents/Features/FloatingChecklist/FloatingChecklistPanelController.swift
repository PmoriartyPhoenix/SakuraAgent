import AppKit
import SwiftUI

/// A thin `NSPanel` wrapper configured exactly as the plan calls for: stays
/// above the browser without stealing focus, follows the user across
/// Spaces and over full-screen apps. No ready-made package fit this need
/// (see `Docs/Decisions/Package-Choices.md`), so this hand-rolls the
/// handful of AppKit settings involved rather than writing a bespoke
/// `NSWindow` subclass.
@MainActor
final class FloatingChecklistPanelController {
    let panel: NSPanel

    /// `contentViewController` is typically an `NSHostingController` around
    /// `FloatingChecklistContentView`, injected by the caller so this
    /// controller stays AppKit-only and testable without SwiftUI.
    init(contentViewController: NSViewController? = nil) {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 480),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        // Floating above normal windows, but non-activating so clicking an
        // item never pulls focus from the browser — it only becomes key
        // when the user types in the quick-ask field (plan: "it becomes
        // key only when she types in the quick-ask field").
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        // Stays visible on every Space and above full-screen apps (plan:
        // "Join all Spaces and appear over full-screen browser windows").
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // Remembers position and size across launches for free, via
        // AppKit's own mechanism (plan: "remember position and size").
        panel.setFrameAutosaveName("SakuraAgent.FloatingChecklistPanel")
        panel.contentViewController = contentViewController
        self.panel = panel
    }

    func show() {
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    func toggleVisibility() {
        if panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    /// Replaces the hosted SwiftUI content. Call once per plan/session — the
    /// hosted view's own `@State` (see `FloatingChecklistHostView`) handles
    /// reacting to further changes, so this doesn't need to be called again
    /// on every update.
    func setContent<Content: View>(@ViewBuilder _ content: () -> Content) {
        panel.contentViewController = NSHostingController(rootView: content())
    }
}
