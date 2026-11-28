import SwiftUI
import ManifoldKit
import AppKit
import UniformTypeIdentifiers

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
    let onAttachDocument: (Result<URL, Error>) -> Void
    @ViewBuilder let emptyState: () -> EmptyState

    @Environment(ChatViewModel.self) private var viewModel
    @State private var isShowingAttachmentImporter = false
    @State private var isCloudBannerDismissed = false

    private static var bottomAnchorID: String { "panel-chat-bottom" }
    private static var transcriptHorizontalMargin: CGFloat { 20 }

    var body: some View {
        VStack(spacing: 0) {
            transcript
            EnsembleThinkingView(reporter: coordinator.ensembleStatusReporter)
            // Not dismissable: while a cloud model is the main model, every message goes to it.
            if let mainService = coordinator.activeCloudMainService {
                HStack(spacing: 6) {
                    CloudServiceBadge(service: mainService)
                    Text(String(localized: "is answering — your messages and attachments are sent to \(mainService.displayName)."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(String(localized: "Use Local Model")) { coordinator.returnToLocalModel() }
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
                    if isWaitingForReply {
                        BouncingEllipsisView()
                    }
                    Color.clear.frame(height: 1).id(Self.bottomAnchorID)
                }
                // Matches where the text inside the input box starts: its 12 pt outer margin
                // plus the box's own inner padding.
                .padding(.horizontal, Self.transcriptHorizontalMargin)
                .padding(.vertical, 8)
            }
            .onChange(of: viewModel.messages.last?.content) { _, _ in
                proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
            }
            .onChange(of: viewModel.messages.count) { _, _ in
                proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
            }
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
            MessageBubbleView(message: displayed, isStreaming: isStreaming, isPinned: false)
            // Hidden entirely when everything ran locally.
            CloudTransmissionSummaryView(transmissions: cloudTransmissions)
        }
            .contextMenu {
                Button(String(localized: "Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(message.content, forType: .string)
                }
                if message.role == .assistant, message.id == viewModel.messages.last?.id, !viewModel.isGenerating {
                    Button(String(localized: "Regenerate")) {
                        Task { await viewModel.regenerateLastResponse() }
                    }
                }
            }
    }

    /// What to draw for `message`: equation text prettified, the panel
    /// agents' notes shown as a Thinking block above the answer, and — while
    /// a panel reply is still streaming — only that Thinking block, so the
    /// answer appears whole once it's finished.
    static func displayMessage(_ message: ChatMessage, isStreaming: Bool, panelNotes: [EnsembleAgentNote]) -> ChatMessage {
        var displayed = message
        var parts = message.contentParts.map { part -> MessagePart in
            guard case .text(let text) = part else { return part }
            let prettified = EquationTextPrettifier.prettify(text, role: message.role)
            // Replies keep the line structure the model wrote when drawn as Markdown.
            return .text(message.role == .assistant ? ReplyLineBreakFormatter.format(prettified) : prettified)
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
            parts.append(.text(String(localized: "The model finished thinking but didn't write an answer. Right-click this message and choose Regenerate to try again.")))
        }
        displayed.contentParts = parts
        return displayed
    }

    private var composer: some View {
        @Bindable var bindableViewModel = viewModel
        return VStack(alignment: .leading, spacing: 6) {
            draftAttachmentStrip
            HStack(alignment: .bottom, spacing: 8) {
                attachButton
                composerTextEditor(text: $bindableViewModel.inputText)
                sendOrStopButton
            }
        }
        .padding(12)
        .fileImporter(
            isPresented: $isShowingAttachmentImporter,
            allowedContentTypes: Self.attachableContentTypes,
            allowsMultipleSelection: false
        ) { result in
            handleAttachmentPick(result)
        }
    }

    private func composerTextEditor(text: Binding<String>) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextEditor(text: text)
                .font(.body)
                .frame(minHeight: 36, maxHeight: 120)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel(String(localized: "Message"))
        }
    }

    private static var attachableContentTypes: [UTType] {
        AttachedDocumentTextReader.pickerContentTypes
    }

    private var attachButton: some View {
        Button {
            isShowingAttachmentImporter = true
        } label: {
            Image(systemName: "paperclip").font(.title2).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isGenerating || coordinator.isPanelTurnInFlight)
        .accessibilityLabel(String(localized: "Attach a file"))
        .help(String(localized: "Attach an image or a document (text, Markdown, Pages, Word, PDF, code, math) to this message"))
    }

    /// Thumbnails of images staged for the next message, each removable.
    @ViewBuilder
    private var draftAttachmentStrip: some View {
        if !viewModel.stagedAttachments.isEmpty {
            HStack(spacing: 8) {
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
                            .buttonStyle(.plain)
                            .offset(x: 5, y: -5)
                            .accessibilityLabel(String(localized: "Remove attachment"))
                        }
                    }
                }
            }
        }
    }

    /// Images become draft attachments on the view model; text and Markdown
    /// go to the host, which folds them into the draft as untrusted text.
    private func handleAttachmentPick(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else {
            if case .failure(let error) = result { onAttachDocument(.failure(error)) }
            return
        }
        let contentType = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
            ?? UTType(filenameExtension: url.pathExtension)
        guard let contentType, contentType.conforms(to: .image), let mimeType = contentType.preferredMIMEType else {
            onAttachDocument(.success(url))
            return
        }
        let accessed = url.startAccessingSecurityScopedResource()
        Task {
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            if let data = try? await Task.detached(priority: .userInitiated, operation: { try Data(contentsOf: url) }).value {
                viewModel.attachImage(data, mimeType: mimeType)
            }
        }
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
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Stop"))
        } else {
            Button {
                Task { await coordinator.sendWithPanel() }
            } label: {
                Image(systemName: "arrow.up.circle.fill").font(.title)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityLabel(String(localized: "Send"))
        }
    }
}
