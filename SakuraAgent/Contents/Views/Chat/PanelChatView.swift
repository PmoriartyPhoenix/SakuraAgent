import SwiftUI
import ManifoldKit
import AppKit
import UniformTypeIdentifiers
import MarkdownUI

/// The app's own chat screen, replacing ManifoldKit's `ChatView` — which
/// always draws its own Send button and can't be told to route sends through
/// the Ensemble panel. Runs on ManifoldKit's `ChatViewModel` (messages,
/// streaming, tools, persistence all unchanged); only the transcript and the
/// input box are drawn here. Every send goes through
/// `ChatRuntimeCoordinator.sendWithPanel()`.
struct PanelChatView<EmptyState: View>: View {
    let coordinator: ChatRuntimeCoordinator
    /// Called with a picked text/Markdown file; the host reads, sanitizes and
    /// adds it to the draft (images are handled here, as draft attachments).
    /// Opens the window's attach picker, the same one the toolbar's attach button opens.
    let onRequestAttachment: () -> Void
    /// The file the Website Helper is currently following as its plan, or `nil`. Shown as a line
    /// above the composer so it is always clear a file is being used for instructions.
    let instructionsFileName: String?
    let onClearInstructions: () -> Void
    @ViewBuilder let emptyState: () -> EmptyState

    @Environment(ChatViewModel.self) private var viewModel
    @State private var isCloudBannerDismissed = false

    private static var bottomAnchorID: String { "panel-chat-bottom" }
    private static var transcriptHorizontalMargin: CGFloat { 20 }

    var body: some View {
        VStack(spacing: 0) {
            transcript
            // Not dismissable: while a cloud model is the main model, every message goes to it.
            if let mainService = coordinator.activeCloudMainService {
                HStack(spacing: 6) {
                    CloudServiceBadge(service: mainService)
                    Text(appString("is answering — your messages and attachments are sent to \(mainService.displayName)."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(appString("Use Local Model")) { coordinator.returnToLocalModel() }
                    .help(appString("Switch back to a local model on this Mac"))
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .background(Color.orange.opacity(0.12))
            }
            if !isCloudBannerDismissed, coordinator.activeCloudMainService == nil {
                CloudEligibilityBanner(services: coordinator.eligibleCloudServices, onDismiss: { isCloudBannerDismissed = true })
            }
            composer
        }
    }

    private var visibleMessages: [ChatMessage] {
        viewModel.messages.filter { $0.hasVisibleContent || $0.role == .assistant }
    }

    /// The assistant is working but hasn't written anything for this turn yet.
    private var isWaitingForReply: Bool {
        guard coordinator.isPanelTurnInFlight || viewModel.isGenerating else { return false }
        guard let lastMessage = viewModel.messages.last else { return true }
        return !(lastMessage.role == .assistant && lastMessage.hasVisibleContent)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if visibleMessages.isEmpty {
                        emptyState()
                    }
                    ForEach(visibleMessages) { message in
                        bubble(for: message)
                    }
                    if let pending = coordinator.pendingUserMessage, viewModel.messages.count <= pending.baselineMessageCount {
                        MessageBubbleView(
                            message: ChatMessage(role: .user, content: pending.text, sessionID: viewModel.activeSession?.id ?? UUID()),
                            isStreaming: false,
                            isPinned: false
                        )
                    }
                    // The panel's live progress sits in the conversation, under the message it answers;
                    // the dots cover the wait before and after it.
                    EnsembleThinkingView(reporter: coordinator.ensembleStatusReporter)
                    if isWaitingForReply, !coordinator.ensembleStatusReporter.isPanelRunning {
                        BouncingEllipsisView()
                    }
                    Color.clear.frame(height: 1).id(Self.bottomAnchorID)
                }
                // Matches where the text inside the input box starts: its 12 pt outer margin
                // plus the box's own inner padding.
                .padding(.horizontal, Self.transcriptHorizontalMargin)
                .padding(.vertical, 8)
            }
            // Follows the conversation to the bottom: the sent message, the waiting dots, and
            // every streamed update. The scroll is repeated a moment later because the new
            // content (a Markdown reply especially) only reaches its full height after layout.
            .onChange(of: viewModel.messages.last?.content) { _, _ in scrollToBottom(proxy) }
            .onChange(of: viewModel.messages.count) { _, _ in scrollToBottom(proxy) }
            .onChange(of: coordinator.pendingUserMessage) { _, _ in scrollToBottom(proxy) }
            .onChange(of: isWaitingForReply) { _, _ in scrollToBottom(proxy) }
            .onChange(of: coordinator.ensembleStatusReporter.isPanelRunning) { _, _ in scrollToBottom(proxy) }
            .onChange(of: coordinator.ensembleStatusReporter.panelNotes.count) { _, _ in scrollToBottom(proxy) }
            .onChange(of: viewModel.isGenerating) { _, _ in scrollToBottom(proxy) }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
        }
    }

    private func bubble(for message: ChatMessage) -> some View {
        let isStreaming = viewModel.isGenerating && message.id == viewModel.messages.last?.id
        let displayed = Self.displayMessage(
            message,
            isStreaming: isStreaming,
            // The agents' notes ride along as a Thinking block: shown live
            // while the panel works (`EnsembleThinkingView`), then collapsed
            // by ManifoldKit's `ThinkingBlockView` once the reply is done.
            panelNotes: coordinator.panelNotes(for: message)
        )
        let cloudTransmissions = CloudTransmission.derive(from: coordinator.panelNotes(for: message))
        return VStack(alignment: .leading, spacing: 2) {
            if displayed.role == .assistant {
                assistantContent(for: displayed, isStreaming: isStreaming)
            } else {
                MessageBubbleView(message: displayed, isStreaming: isStreaming, isPinned: false)
            }
            // Hidden entirely when everything ran locally.
            CloudTransmissionSummaryView(transmissions: cloudTransmissions)
        }
            .contextMenu {
                Button(appString("Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(message.content, forType: .string)
                }
                .help(appString("Copy this reply"))
                if message.role == .assistant, message.id == viewModel.messages.last?.id, !viewModel.isGenerating {
                    Button(appString("Regenerate")) {
                        Task { await viewModel.regenerateLastResponse() }
                    }
                    .help(appString("Ask for a new answer to the same question"))
                }
            }
    }

    /// An assistant reply. ManifoldKit draws reply text through SwiftUI's `Text`, which
    /// ignores Markdown block structure (lists, headings, paragraph breaks) and so runs
    /// them together. The text is drawn here with MarkdownUI instead; everything else in
    /// the message (the Thinking block, tool calls) still goes through ManifoldKit's bubble.
    @ViewBuilder
    private func assistantContent(for message: ChatMessage, isStreaming: Bool) -> some View {
        let replyText = message.contentParts.compactMap { part -> String? in
            if case .text(let text) = part { return text }
            return nil
        }.joined(separator: "\n\n")
        let otherParts = Self.messageWithoutText(message)
        if !otherParts.contentParts.isEmpty {
            MessageBubbleView(message: otherParts, isStreaming: isStreaming, isPinned: false)
        }
        if !replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Markdown(replyText)
                    .markdownTheme(.sakuraChat)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // Once the reply is finished: copy all of it, as it is shown.
                if !isStreaming {
                    HStack {
                        Spacer()
                        CopyTextButton(
                            title: appString("Copy response"),
                            help: appString("Copy this whole reply as it is shown"),
                            text: { AssistantReplyCopy.displayedText(fromMarkdown: replyText) }
                        )
                    }
                }
            }
            .padding(12)
            .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    /// `message` with its text parts removed — the Thinking block, tool calls and the like.
    private static func messageWithoutText(_ message: ChatMessage) -> ChatMessage {
        var stripped = message
        stripped.contentParts = message.contentParts.filter { part in
            if case .text = part { return false }
            return true
        }
        return stripped
    }

    /// What to draw for `message`: equation text prettified, the panel
    /// agents' notes shown as a Thinking block above the answer, and — while
    /// a panel reply is still streaming — only that Thinking block, so the
    /// answer appears whole once it's finished.
    static func displayMessage(_ message: ChatMessage, isStreaming: Bool, panelNotes: [EnsembleAgentNote]) -> ChatMessage {
        var displayed = message
        var parts = message.contentParts.map { part -> MessagePart in
            guard case .text(let text) = part else { return part }
            return .text(EquationTextPrettifier.prettify(text, role: message.role))
        }
        if !panelNotes.isEmpty, message.role == .assistant {
            if isStreaming {
                parts = parts.filter { if case .text = $0 { return false } else { return true } }
            }
            // Cloud notes name their service so the Thinking block shows where each ran.
            let notesText = panelNotes.map { note in
                note.isCloud ? "[\(note.service.shortName)] \(note.title): \(note.displayText ?? note.text)" : "\(note.title): \(note.displayText ?? note.text)"
            }.joined(separator: "\n\n")
            parts.insert(.thinking(notesText), at: 0)
        }
        // A reasoning model can spend its whole output budget thinking and
        // finish without writing any answer; say so instead of leaving only
        // the Thinking block. Tool-call turns legitimately have no text.
        let hasToolPart = parts.contains { part in
            switch part {
            case .toolCall, .toolResult: return true
            default: return false
            }
        }
        if !isStreaming, message.role == .assistant, !message.hasVisibleContent, !hasToolPart {
            parts.append(.text(appString("The model finished thinking but didn't write an answer. Right-click this message and choose Regenerate to try again.")))
        }
        displayed.contentParts = parts
        return displayed
    }

    private var composer: some View {
        @Bindable var bindableViewModel = viewModel
        return VStack(alignment: .leading, spacing: 6) {
            instructionsBanner
            draftAttachmentStrip
            HStack(alignment: .bottom, spacing: 8) {
                attachButton
                composerTextEditor(text: $bindableViewModel.inputText)
                sendOrStopButton
            }
        }
        .padding(12)
    }

    private func composerTextEditor(text: Binding<String>) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextEditor(text: text)
                .font(.body)
                .frame(minHeight: 36, maxHeight: 120)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel(appString("Message"))
        }
    }

    private var attachButton: some View {
        Button {
            onRequestAttachment()
        } label: {
            Image(systemName: "paperclip").font(.title2).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isGenerating || coordinator.isPanelTurnInFlight)
        .accessibilityLabel(appString("Attach a file"))
        .help(appString("Attach an image or a document (text, Markdown, Pages, Word, PDF, code, math) to this message"))
    }

    /// Thumbnails of images staged for the next message, each removable.
    @ViewBuilder
    private var draftAttachmentStrip: some View {
        let attachedDocuments = coordinator.attachedDocumentStore.documents
        if !viewModel.stagedAttachments.isEmpty || !attachedDocuments.isEmpty {
            HStack(spacing: 8) {
                ForEach(attachedDocuments, id: \.fileName) { document in
                    attachedDocumentChip(document)
                }
                ForEach(Array(viewModel.stagedAttachments.enumerated()), id: \.offset) { index, part in
                    if case .image(let data, _, _) = part, let image = NSImage(data: data) {
                        ZStack(alignment: .topTrailing) {
                            Image(nsImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            Button {
                                viewModel.removeStagedAttachment(at: index)
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.white, .black.opacity(0.7))
                            }
                            .help(appString("Remove this image from the message"))
                            .buttonStyle(.plain)
                            .offset(x: 5, y: -5)
                            .accessibilityLabel(appString("Remove attachment"))
                        }
                    }
                }
            }
        }
    }

    /// "Using this file for instructions": shown while a plan file drives the Website Helper's checklist.
    @ViewBuilder
    private var instructionsBanner: some View {
        if let instructionsFileName {
            HStack(spacing: 6) {
                Image(systemName: "checklist")
                Text(appString("Using this file for instructions")).fontWeight(.semibold)
                Text(instructionsFileName).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Button {
                    onClearInstructions()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .help(appString("Stop using this file for instructions"))
                .buttonStyle(.plain)
                .accessibilityLabel(appString("Stop using this file for instructions"))
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    /// An attached document, shown by file name only: its text is reference material the assistant
    /// reads on demand, not part of the message.
    private func attachedDocumentChip(_ document: AttachedDocument) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "doc.text")
            Text(document.fileName).lineLimit(1).truncationMode(.middle)
            Button {
                Task { await coordinator.removeAttachedDocument(fileName: document.fileName) }
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .help(appString("Remove this document"))
            .buttonStyle(.plain)
            .accessibilityLabel(appString("Remove attachment"))
        }
        .font(.callout)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.quaternary, in: Capsule())
        .frame(maxWidth: 240)
    }

    private var canSend: Bool {
        (!viewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !viewModel.stagedAttachments.isEmpty)
            && viewModel.isModelLoaded
            && !viewModel.isGenerating
            && !coordinator.isPanelTurnInFlight
    }

    @ViewBuilder
    private var sendOrStopButton: some View {
        if viewModel.isGenerating {
            Button {
                viewModel.stopGeneration()
            } label: {
                Image(systemName: "stop.circle.fill").font(.title)
            }
            .help(appString("Stop the reply"))
            .buttonStyle(.plain)
            .accessibilityLabel(appString("Stop"))
        } else {
            Button {
                Task { await coordinator.sendWithPanel() }
            } label: {
                Image(systemName: "arrow.up.circle.fill").font(.title)
            }
            .help(appString("Send your message"))
            .buttonStyle(.plain)
            .disabled(!canSend)
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityLabel(appString("Send"))
        }
    }
}
