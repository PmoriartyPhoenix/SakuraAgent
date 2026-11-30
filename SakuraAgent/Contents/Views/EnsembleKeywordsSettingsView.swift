import SwiftUI

extension EnsembleKeywordClassification {
    var title: String {
        switch self {
        case .smallTalk: return String(localized: "Small talk")
        case .status: return String(localized: "Status check")
        case .freshFacts: return String(localized: "Fresh facts")
        case .math: return String(localized: "Math")
        case .complex: return String(localized: "Needs depth")
        }
    }

    /// Shown as the tooltip: which agents a keyword of this kind sets running.
    var agentsDescription: String {
        switch self {
        case .smallTalk:
            return String(localized: "Runs no agents. When the whole message is this phrase, only your main local model answers — no panel, no math check, no web search.")
        case .status:
            return String(localized: "Runs only the status agent. When the whole message is this phrase (\"how are you?\"), the reply reports the app's real status — the main model, installed local models, web search and the panel — instead of running the panel or searching the web.")
        case .freshFacts:
            return String(localized: "Runs the web search agent (where web search is allowed for the current mode) together with the full model panel. Use for news, prices, weather and anything that changes.")
        case .math:
            return String(localized: "Runs the math agents: the Python (SymPy) solver and step-by-step working. If the problem can't be solved, the full model panel runs instead, with no web search.")
        case .complex:
            return String(localized: "Runs the full panel of local models (and enabled cloud models) instead of just one, with no web search. Use for explanations, comparisons, writing and code.")
        }
    }
}

/// Settings → Ensemble: the keywords the question planner uses to decide
/// which agents a question gets. The planner's built-in keywords always
/// apply; the ones listed here are the user's own additions, each filed
/// under a classification that decides which agents run.
struct EnsembleKeywordsSettingsView: View {
    private let store = EnsembleKeywordStore()

    @State private var rules: [EnsembleKeywordRule]
    @State private var newKeyword = ""
    @State private var newClassification: EnsembleKeywordClassification = .freshFacts

    init() {
        _rules = State(initialValue: EnsembleKeywordStore().rules)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Question keywords"))
                .font(.headline)
            Text(String(localized: "Words and phrases that tell Ensemble which agents a question needs. Built-in keywords always apply; add your own below. Hover a classification to see what it runs."))
                .font(.caption)
                .foregroundStyle(.secondary)

            legend

            if rules.isEmpty {
                Text(String(localized: "No keywords added yet."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(rules) { rule in
                    ruleRow(rule)
                }
            }

            addRow
        }
    }

    private var legend: some View {
        HStack(spacing: 6) {
            ForEach(EnsembleKeywordClassification.allCases) { classification in
                Text(classification.title)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
                    .help(classification.agentsDescription)
            }
        }
    }

    private func ruleRow(_ rule: EnsembleKeywordRule) -> some View {
        HStack {
            Text(rule.keyword)
                .frame(maxWidth: .infinity, alignment: .leading)
            Picker(String(localized: "Classification"), selection: classificationBinding(for: rule)) {
                ForEach(EnsembleKeywordClassification.allCases) { classification in
                    Text(classification.title).tag(classification)
                }
            }
            .labelsHidden()
            .fixedSize()
            .help(rule.classification.agentsDescription)
            Button {
                store.remove(id: rule.id)
                rules = store.rules
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(String(localized: "Remove keyword \(rule.keyword)"))
            .help(String(localized: "Remove this keyword"))
        }
    }

    private var addRow: some View {
        HStack {
            TextField(String(localized: "Keyword or phrase"), text: $newKeyword)
                .textFieldStyle(.roundedBorder)
                .onSubmit(addKeyword)
            Picker(String(localized: "Classification"), selection: $newClassification) {
                ForEach(EnsembleKeywordClassification.allCases) { classification in
                    Text(classification.title).tag(classification)
                }
            }
            .labelsHidden()
            .fixedSize()
            .help(newClassification.agentsDescription)
            Button(String(localized: "Add"), action: addKeyword)
            .help(String(localized: "Add this keyword to the list"))
                .disabled(EnsembleKeywordStore.normalized(newKeyword).isEmpty)
        }
    }

    private func classificationBinding(for rule: EnsembleKeywordRule) -> Binding<EnsembleKeywordClassification> {
        Binding(
            get: { rule.classification },
            set: { newValue in
                store.setClassification(newValue, for: rule.id)
                rules = store.rules
            }
        )
    }

    private func addKeyword() {
        guard store.add(keyword: newKeyword, classification: newClassification) else { return }
        newKeyword = ""
        rules = store.rules
    }
}
