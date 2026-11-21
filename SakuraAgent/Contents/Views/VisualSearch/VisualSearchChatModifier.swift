import SwiftUI
import ManifoldKit

/// Bundles the inspector presentation and the two `VisualSearchStore`
/// hooks into one `.modifier(_:)` call instead of three separate chained
/// modifiers on `MainChatWindowView`'s already very long body — folding
/// them in directly tipped an unrelated, pre-existing expression over the
/// type-checker's time limit.
struct VisualSearchChatModifier: ViewModifier {
    let store: VisualSearchStore
    let coordinator: ChatRuntimeCoordinator
    let languageController: LanguagePreferenceController
    @Binding var isShowingInspector: Bool
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content
            .inspector(isPresented: $isShowingInspector) {
                VisualSearchInspectorView(
                    store: store,
                    documentSearchScope: coordinator.documentSearchScope,
                    onFoldersChanged: { Task { await coordinator.installToolSources() } }
                )
                .inspectorColumnWidth(min: 260, ideal: 300, max: 400)
            }
            // Results are never opened automatically — a finished graph only
            // makes the toolbar button glow (`hasUnseenResults`); opening
            // the inspector, from any entry point, clears that.
            .onChange(of: isShowingInspector) { _, isShowing in
                if isShowing { store.markResultsSeen() }
            }
            .onChange(of: store.mapRevision) { _, newRevision in
                guard newRevision != nil, store.mapOwnerID == coordinator.id else { return }
                openWindow(id: "map-results")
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
}
