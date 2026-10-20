import SwiftUI

/// The "Check my answer" popup — appears only when
/// `HomeworkAnswerPatternDetector` flags a chat message, never a standing
/// affordance. Shows the detected problem/answer split, editable so a
/// misparse can be corrected, with the problem typeset (long division
/// drawn properly via `LongDivisionView`, other math beautified via
/// `MathExpressionBeautifier`) before running the check.
struct HomeworkAnswerCheckPopupView: View {
    let language: SupportedLanguage
    let onDismiss: () -> Void

    @State private var problemText: String
    @State private var answerText: String
    @State private var result: HomeworkCheckResult?
    @State private var isChecking = false

    private let checker = HomeworkAnswerChecker()

    init(split: HomeworkAnswerSplit, language: SupportedLanguage, onDismiss: @escaping () -> Void) {
        self.language = language
        self.onDismiss = onDismiss
        _problemText = State(initialValue: split.problem)
        _answerText = State(initialValue: split.answer)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Check my answer"))
                .font(.headline)

            typesetPreview

            TextField(String(localized: "Problem"), text: $problemText, axis: .vertical)
                .textFieldStyle(.roundedBorder)
            TextField(String(localized: "Your answer"), text: $answerText)
                .textFieldStyle(.roundedBorder)

            if let result {
                resultView(result)
            }

            HStack {
                Button(String(localized: "Cancel"), action: onDismiss)
                    .buttonStyle(.plain)
                Spacer()
                Button(String(localized: "Check")) {
                    Task { await runCheck() }
                }
                .disabled(problemText.isEmpty || answerText.isEmpty || isChecking)
            }
        }
        .padding()
        .frame(minWidth: 360)
    }

    /// A division problem (`"89 / 7"`) gets the drawn bracket notation;
    /// anything else that looks mathematical gets the Unicode-beautified
    /// text; plain non-math problems (a geography question, say) show as
    /// typed, with no typesetting applied.
    @ViewBuilder
    private var typesetPreview: some View {
        if let division = Self.parseDivision(problemText) {
            LongDivisionView(dividend: division.dividend, divisor: division.divisor)
        } else if Self.looksMathematical(problemText) {
            Text(MathExpressionBeautifier.beautify(problemText))
                .font(.system(size: 18, design: .monospaced))
        }
    }

    private func resultView(_ result: HomeworkCheckResult) -> some View {
        HStack(spacing: 6) {
            Image(systemName: result.verdict == .correct ? "checkmark.circle.fill" : "arrow.counterclockwise.circle")
                .foregroundStyle(result.verdict == .correct ? .green : .orange)
            Text(result.hint)
            if !result.isConfident {
                Text(String(localized: "(not fully sure)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func runCheck() async {
        isChecking = true
        defer { isChecking = false }
        result = await checker.check(problem: problemText, studentAnswer: answerText, language: language)
    }

    private static func looksMathematical(_ text: String) -> Bool {
        text.contains(where: \.isNumber) && text.contains(where: { "+-*/=^".contains($0) })
    }

    private static func parseDivision(_ text: String) -> (dividend: String, divisor: String)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = try? NSRegularExpression(pattern: #"^\s*(\d+(?:\.\d+)?)\s*/\s*(\d+(?:\.\d+)?)\s*$"#) else { return nil }
        let nsText = trimmed as NSString
        guard let match = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: nsText.length)),
              let dividendRange = Range(match.range(at: 1), in: trimmed),
              let divisorRange = Range(match.range(at: 2), in: trimmed)
        else { return nil }
        return (String(trimmed[dividendRange]), String(trimmed[divisorRange]))
    }
}
