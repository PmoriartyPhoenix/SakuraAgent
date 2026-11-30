import AppKit
import SwiftUI

/// The "act on the last response" popup — opened by `MainChatWindowView`'s
/// chat-trigger banner for the bare-phrase (whole draft) form of a
/// translate or kanji-lookup trigger. Display-only, never a transcript
/// edit: there's no supported way to inject a message into the chat
/// history without sending it through the model (confirmed via research
/// into `ChatViewModel`'s API before this was built), so this is read-only
/// the same way `HomeworkAnswerCheckPopupView` computes something from the
/// conversation without touching it — whose shape this mirrors exactly.
struct TranslatedResponsePopupView: View {
    let action: ChatTriggerAction
    let kind: ChatTriggerKind
    let sourceText: String
    let onDismiss: () -> Void

    @State private var result: String?
    @State private var isRunning = false
    @State private var didFail = false

    private let runner = ChatTriggerActionRunner()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(action.summary)
                .font(.headline)

            Text(sourceText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(4)
                .textSelection(.enabled)

            Divider()

            Group {
                if isRunning {
                    ProgressView()
                        .frame(maxWidth: .infinity, alignment: .center)
                } else if let result {
                    Text(result)
                        .font(.body)
                        .textSelection(.enabled)
                } else if didFail {
                    Text(String(localized: "Couldn't do that — try again."))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 40)

            HStack {
                if result != nil {
                    Button(String(localized: "Copy"), action: copyResult)
                    .help(String(localized: "Copy the translation"))
                        .buttonStyle(.plain)
                }
                Spacer()
                if didFail {
                    Button(String(localized: "Try Again")) {
                        Task { await run() }
                    }
                }
                Button(String(localized: "Done"), action: onDismiss)
                .help(String(localized: "Close this window"))
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(minWidth: 360)
        .task { await run() }
    }

    private func run() async {
        isRunning = true
        didFail = false
        let outcome = await runner.run(action: action, kind: kind, on: sourceText)
        isRunning = false
        if let outcome {
            result = outcome
        } else {
            didFail = true
        }
    }

    private func copyResult() {
        guard let result else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result, forType: .string)
    }
}
