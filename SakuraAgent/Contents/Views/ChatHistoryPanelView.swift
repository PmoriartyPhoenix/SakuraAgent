import SwiftUI
import ManifoldKit

/// Sheet opened by `MainChatWindowView`'s history button. Wraps ManifoldKit's
/// own `SessionListView` — selecting a row only updates
/// `sessionManager.activeSession`; the bridge over to the live `ChatView`
/// happens back in `MainChatWindowView`'s `.onChange(of:)`, which also
/// dismisses this sheet once the switch completes.
struct ChatHistoryPanelView: View {
    let coordinator: ChatRuntimeCoordinator
    @Binding var isPresented: Bool

    var body: some View {
        NavigationStack {
            SessionListView()
                .environment(coordinator.sessionManager)
                .navigationTitle(String(localized: "Chat History"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(String(localized: "Done")) { isPresented = false }
                        .help(String(localized: "Close the chat history"))
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            Task {
                                await coordinator.startNewConversation()
                                isPresented = false
                            }
                        } label: {
                            Label(String(localized: "New Chat"), systemImage: "square.and.pencil")
                        }
                        .help(String(localized: "Start a new chat"))
                        .accessibilityLabel(String(localized: "New chat"))
                    }
                }
        }
        .frame(minWidth: 360, minHeight: 420)
    }
}
