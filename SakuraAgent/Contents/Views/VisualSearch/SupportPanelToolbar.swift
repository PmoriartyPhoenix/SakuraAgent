import SwiftUI
import AppKit

/// Whether the window the user is working in is full screen — there is no
/// room beside the chat then, so panels open as windows instead.
@MainActor
enum KeyWindowFullScreen {
    static var isActive: Bool { NSApp.keyWindow?.styleMask.contains(.fullScreen) ?? false }
}

/// One toolbar button per panel: lit (accent) when the panel has something to
/// show, greyed out and disabled when it doesn't — except an open slide-out,
/// which can always be closed. `isPulsing` marks fresh, unseen results.
struct SupportPanelToolbarButton: View {
    let panel: SupportPanel
    let isAvailable: Bool
    let isOpen: Bool
    var isPulsing = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(panel.title, systemImage: panel.systemImage)
                .symbolVariant(isOpen ? .fill : .none)
                .foregroundStyle(isAvailable ? Color.accentColor : Color.secondary)
                .symbolEffect(.pulse, options: .repeating, isActive: isPulsing && isAvailable)
        }
        .disabled(!isAvailable && !isOpen)
        .help(panel.title)
        .accessibilityLabel(isOpen
            ? appString("Close \(panel.title) panel")
            : appString("Open \(panel.title) panel"))
    }
}

/// The map, links, graph, math and folders buttons. A press opens the panel
/// as the slide-out (replacing any other) or, in full screen, as a window.
struct SupportPanelToolbar: View {
    let store: VisualSearchStore
    /// Whether the store's results belong to this chat window.
    let ownsResults: Bool
    @Binding var slideOutPanel: SupportPanel?
    /// The guide button is only offered while the Website Helper is the active mode.
    var showsGuide = false
    /// The folders button belongs to General Helper, the one mode that searches documents.
    var showsFolders = true
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ForEach(SupportPanel.allCases.filter { ($0 != .guide || showsGuide) && ($0 != .folders || showsFolders) }) { panel in
            SupportPanelToolbarButton(
                panel: panel,
                isAvailable: panel == .folders || panel == .guide || (ownsResults && store.isAvailable(panel)),
                isOpen: slideOutPanel == panel,
                isPulsing: panel == .graph && store.hasUnseenResults && ownsResults
            ) {
                if panel == .graph { store.markResultsSeen() }
                apply(PanelPresentationPolicy.toggle(panel, current: slideOutPanel, isFullScreen: KeyWindowFullScreen.isActive))
            }
        }
    }

    private func apply(_ presentation: PanelPresentation) {
        slideOutPanel = presentation.slideOut
        if let window = presentation.windowToOpen { openWindow(id: window.windowID) }
    }
}
