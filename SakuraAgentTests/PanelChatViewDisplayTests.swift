import Testing
import SwiftUI
import ManifoldKit
@testable import SakuraAgent

struct PanelChatViewDisplayTests {
    private let notes = [EnsembleAgentNote(kind: .model, title: "qwen3:4b", text: "pink")]

    private func assistantMessage(_ text: String) -> ChatMessage {
        ChatMessage(role: .assistant, content: text, sessionID: UUID())
    }

    @Test func panelNotesBecomeAThinkingPartBeforeTheAnswer() {
        let displayed = PanelChatView<EmptyView>.displayMessage(assistantMessage("The answer"), isStreaming: false, panelNotes: notes)
        guard case .thinking(let text, _) = displayed.contentParts.first else {
            Issue.record("expected a leading thinking part")
            return
        }
        #expect(text.contains("qwen3:4b"))
        #expect(displayed.contentParts.contains { if case .text = $0 { return true } else { return false } })
    }

    @Test func theAnswerTextIsHeldBackWhileAPanelReplyStreams() {
        let displayed = PanelChatView<EmptyView>.displayMessage(assistantMessage("partial"), isStreaming: true, panelNotes: notes)
        #expect(!displayed.contentParts.contains { if case .text = $0 { return true } else { return false } })
    }

    @Test func aFinishedReplyWithNoAnswerGetsAFallbackNotice() {
        let thinkingOnly = ChatMessage(role: .assistant, contentParts: [.thinking("pondering")], sessionID: UUID())
        let displayed = PanelChatView<EmptyView>.displayMessage(thinkingOnly, isStreaming: false, panelNotes: [])
        #expect(displayed.hasVisibleContent)
    }

    @Test func aStreamingReplyGetsNoFallbackNotice() {
        let displayed = PanelChatView<EmptyView>.displayMessage(assistantMessage(""), isStreaming: true, panelNotes: [])
        #expect(!displayed.hasVisibleContent)
    }

    @Test func noNotesLeavesTheMessageAnswerIntact() {
        let displayed = PanelChatView<EmptyView>.displayMessage(assistantMessage("plain"), isStreaming: true, panelNotes: [])
        #expect(displayed.contentParts.contains { if case .text = $0 { return true } else { return false } })
    }
}
