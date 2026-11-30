import SwiftUI

/// A custom trigger is a shortcut: the phrase you type, and the prompt that gets
/// put into your message when you type it. "Suggest" is an optional helper
/// that fills both in from a plain description — nothing is saved until you
/// press Save, and every field stays editable.
struct AddChatTriggerSheetView: View {
    let store: ChatTriggerSettingsStore
    let onDone: () -> Void

    @State private var triggerPhrase = ""
    @State private var prompt = ""
    @State private var displayName = ""
    @State private var helpDescription = ""
    @State private var isShowingHelper = false
    @State private var isSuggesting = false
    @State private var didFail = false

    private let suggester = ChatTriggerRuleSuggester()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(appString("Add a Custom Trigger"))
                .font(.headline)

            VStack(alignment: .leading, spacing: 4) {
                Text(appString("Trigger"))
                TextField(appString("e.g. formal"), text: $triggerPhrase)
                    .textFieldStyle(.roundedBorder)
                Text(appString("What you type. \"formal\" alone puts in the prompt; \"formal: some text\" puts in the prompt with that text."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(appString("Prompt"))
                TextField(appString("e.g. Rewrite the text so it sounds professional and polite."), text: $prompt, axis: .vertical)
                    .lineLimit(3...6)
                    .textFieldStyle(.roundedBorder)
                Text(appString("Put into your message when you use the trigger. Write {text} where the text after the colon should go; otherwise it is added after the prompt."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(appString("Name (optional)"))
                TextField(appString("Shown in the banner and Settings"), text: $displayName)
                    .textFieldStyle(.roundedBorder)
            }

            DisclosureGroup(appString("Help me write it"), isExpanded: $isShowingHelper) {
                VStack(alignment: .leading, spacing: 6) {
                    TextField(appString("Describe what you want, in your own words"), text: $helpDescription, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        Button(appString("Suggest")) { Task { await suggest() } }
                        .help(appString("Ask the assistant to suggest a rule for this phrase"))
                            .disabled(helpDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSuggesting)
                        if isSuggesting { ProgressView().controlSize(.small) }
                        if didFail {
                            Text(appString("Couldn't come up with a suggestion — try rewording it."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.top, 4)
            }

            HStack {
                Button(appString("Cancel"), action: onDone)
                .help(appString("Close without saving your changes"))
                    .buttonStyle(.plain)
                Spacer()
                Button(appString("Save"), action: save)
                    .buttonStyle(.borderedProminent)
                    .disabled(!Self.canSave(triggerPhrase: triggerPhrase, prompt: prompt))
            }
        }
        .padding()
        .frame(minWidth: 420)
    }

    /// Both the phrase and the prompt are required.
    static func canSave(triggerPhrase: String, prompt: String) -> Bool {
        !triggerPhrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The trigger as it will be saved; the name falls back to the phrase.
    static func makeTrigger(triggerPhrase: String, prompt: String, displayName: String) -> ChatTrigger {
        let phrase = triggerPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return ChatTrigger(
            id: UUID(),
            phrases: [phrase],
            action: ChatTriggerAction(
                summary: name.isEmpty ? phrase : name,
                instruction: prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            ),
            isBuiltIn: false,
            kind: .custom
        )
    }

    private func suggest() async {
        isSuggesting = true
        didFail = false
        let result = await suggester.suggest(description: helpDescription)
        isSuggesting = false
        guard let result else {
            didFail = true
            return
        }
        triggerPhrase = result.phrase
        displayName = result.summary
        prompt = result.instruction
    }

    private func save() {
        store.addCustomTrigger(Self.makeTrigger(triggerPhrase: triggerPhrase, prompt: prompt, displayName: displayName))
        onDone()
    }
}
