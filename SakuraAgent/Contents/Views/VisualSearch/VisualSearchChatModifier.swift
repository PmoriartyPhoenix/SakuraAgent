import SwiftUI
import ManifoldKit

/// Bundles the slide-out panel and the `VisualSearchStore` hooks into one
/// `.modifier(_:)` call instead of separate chained modifiers on
/// `MainChatWindowView`'s already very long body — folding them in directly
/// tipped an unrelated, pre-existing expression over the type-checker's time
/// limit.
struct VisualSearchChatModifier: ViewModifier {
    let store: VisualSearchStore
    let coordinator: ChatRuntimeCoordinator
    let languageController: LanguagePreferenceController
    /// The one panel showing as the chat window's slide-out (`nil` = closed).
    /// A panel open in its own window is not counted here.
    @Binding var slideOutPanel: SupportPanel?
    /// What the Website Helper's guide panel reads and the presses it reports.
    let planProgressController: WebsitePlanProgressController
    let onStartGuideStep: (WebsitePlanStep) -> Void
    let onFinishGuideStep: (WebsitePlanStep) -> Void
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content
            .inspector(isPresented: Binding(
                get: { slideOutPanel != nil },
                set: { if !$0 { slideOutPanel = nil } }
            )) {
                if let panel = slideOutPanel {
                    VisualSearchInspectorView(
                        store: store,
                        panel: panel,
                        documentSearchScope: coordinator.documentSearchScope,
                        progressController: planProgressController,
                        onStartGuideStep: onStartGuideStep,
                        onFinishGuideStep: onFinishGuideStep,
                        onFoldersChanged: { Task { await coordinator.installToolSources() } },
                        onDetach: { apply(PanelPresentationPolicy.detach($0, current: slideOutPanel)) },
                        onClose: { slideOutPanel = nil }
                    )
                    .inspectorColumnWidth(min: 260, ideal: 340, max: 520)
                }
            }
            // The chat deciding the request calls for a panel (a map, the
            // steps of a math problem, ...): opens it, replacing any other slide-out.
            .onChange(of: store.panelRequest) { _, request in
                guard let request, store.panelRequestOwnerID == coordinator.id else { return }
                apply(PanelPresentationPolicy.open(request.panel, current: slideOutPanel, isFullScreen: KeyWindowFullScreen.isActive))
            }
            .onChange(of: store.reSearchRequest) { _, newRequest in
                guard let newRequest, store.ownerID == coordinator.id else { return }
                let viewModel = coordinator.viewModel
                guard viewModel.isModelLoaded, !viewModel.isGenerating else { return }
                // The picked keyword joins the conversation context and goes
                // through the Ensemble panel like any typed question.
                viewModel.inputText = newRequest.prompt(language: languageController.languageForModelPrompt)
                Task { await coordinator.sendWithPanel() }
            }
    }

    private func apply(_ presentation: PanelPresentation) {
        slideOutPanel = presentation.slideOut
        if let window = presentation.windowToOpen { openWindow(id: window.windowID) }
    }
}
