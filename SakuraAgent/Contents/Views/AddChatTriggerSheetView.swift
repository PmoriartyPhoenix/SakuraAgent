import SwiftUI

/// "Describe it, let the LLM suggest a rule, review before saving" —
/// never saves a suggestion silently; every field here is editable before
/// "Save" is enabled.
struct AddChatTriggerSheetView: View {
    let store: ChatTriggerSettingsStore
    let onDone: () -> Void

    @State private var description = ""
    @State private var suggestedPhrase = ""
    @State private var suggestedSummary = ""
    @State private var suggestedInstruction = ""
    @State private var hasSuggestion = false
    @State private var isSuggesting = false
    @State private var didFail = false

    private let suggester = ChatTriggerRuleSuggester()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Add a Custom Trigger"))
                .font(.headline)

            Text(String(localized: "Describe what you want to happen, in your own words."))
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(String(localized: "e.g. \"when I say 'formal', make my last message sound more professional\""), text: $description, axis: .vertical)
                .textFieldStyle(.roundedBorder)

            Button(String(localized: "Suggest")) {
                Task { await suggest() }
            }
            .disabled(description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSuggesting)

            if isSuggesting {
                ProgressView()
            } else if didFail {
                Text(String(localized: "Couldn't come up with a suggestion — try rewording it."))
                    .foregroundStyle(.secondary)
            } else if hasSuggestion {
                Divider()
                Text(String(localized: "Review before saving:"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LabeledContent(String(localized: "Trigger phrase")) {
                    TextField("", text: $suggestedPhrase).textFieldStyle(.roundedBorder)
                }
                LabeledContent(String(localized: "Display name")) {
                    TextField("", text: $suggestedSummary).textFieldStyle(.roundedBorder)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "Instruction"))
                    TextField("", text: $suggestedInstruction, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                }
            }

            HStack {
                Button(String(localized: "Cancel"), action: onDone)
                    .buttonStyle(.plain)
                Spacer()
                Button(String(localized: "Save"), action: save)
                    .buttonStyle(.borderedProminent)
                    .disabled(!hasSuggestion || suggestedPhrase.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding()
        .frame(minWidth: 380)
    }

    private func suggest() async {
        isSuggesting = true
        didFail = false
        hasSuggestion = false
        let result = await suggester.suggest(description: description)
        isSuggesting = false
        guard let result else {
            didFail = true
            return
        }
        suggestedPhrase = result.phrase
        suggestedSummary = result.summary
        suggestedInstruction = result.instruction
        hasSuggestion = true
    }

    private func save() {
        let trigger = ChatTrigger(
            id: UUID(),
            phrases: [suggestedPhrase.trimmingCharacters(in: .whitespaces)],
            action: ChatTriggerAction(summary: suggestedSummary, instruction: suggestedInstruction),
            isBuiltIn: false,
            kind: .custom
        )
        store.addCustomTrigger(trigger)
        onDone()
    }
}
