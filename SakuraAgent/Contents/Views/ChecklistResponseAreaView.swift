import SwiftUI

/// Compact, expandable response area plus the quick-ask field at the
/// bottom of the floating window (plan: "the reply appears in a compact,
/// expandable response area... Quick-ask text field at the bottom of the
/// floating window for free-form questions about the current step").
/// `onAsk` is injected so this view has no direct dependency on
/// `ChecklistQuickAskResponder` or any network call.
struct ChecklistResponseAreaView: View {
    let onAsk: (String) async -> String

    @State private var questionText = ""
    @State private var responseText: String?
    @State private var isExpanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let responseText, isExpanded {
                ScrollView {
                    Text(responseText)
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 120)
            }

            HStack {
                TextField(String(localized: "Ask about this step..."), text: $questionText)
                    .onSubmit(ask)
                Button(String(localized: "Ask"), action: ask)
                .help(String(localized: "Ask the assistant this question about the step"))
                    .disabled(questionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(8)
    }

    private func ask() {
        let question = questionText
        guard !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        questionText = ""
        isExpanded = true
        Task {
            responseText = await onAsk(question)
        }
    }
}
