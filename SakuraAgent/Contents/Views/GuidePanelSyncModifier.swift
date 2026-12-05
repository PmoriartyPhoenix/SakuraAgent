import SwiftUI

/// Keeps the Website Helper's Guide panel, the chat prompt and the toolbar's slide-out in step.
/// Kept out of `MainChatWindowView`'s body, which is already at the type-checker's limit.
struct GuidePanelSyncModifier: ViewModifier {
    let planProgressController: WebsitePlanProgressController
    let coordinator: ChatRuntimeCoordinator
    let toolbarButtons: ModeToolbarButtons
    @Binding var slideOutPanel: SupportPanel?

    func body(content: Content) -> some View {
        content
            .onChange(of: planProgressController.activePlan) { _, _ in
                // The prompt lists the guide's current step and progress.
                coordinator.applyModeAndLanguage()
            }
            .onChange(of: toolbarButtons) { _, buttons in
                // A slide-out whose button just left the toolbar (Auto or the picker changed the
                // mode) would otherwise stay open with no way back to it.
                if slideOutPanel == .guide, !buttons.websiteHelper { slideOutPanel = nil }
                if slideOutPanel == .folders, !buttons.documentFolders { slideOutPanel = nil }
            }
    }
}
