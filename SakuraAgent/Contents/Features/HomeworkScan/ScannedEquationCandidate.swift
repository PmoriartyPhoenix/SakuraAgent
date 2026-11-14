import Foundation

/// One equation found on a scanned homework page, shown in the correction
/// window before anything is sent to Homework Helper.
nonisolated struct ScannedEquationCandidate: Identifiable, Equatable, Sendable {
    let id: UUID
    /// The problem number printed on the page ("1", "2a"), if one was found.
    var problemNumber: String?
    /// Plain-text form that gets inserted into the chat (what the user edits).
    var plainText: String
    /// LaTeX form used for the live preview.
    var latex: String
    /// Where the matching OCR line sits on the page: normalized 0...1,
    /// origin at the top-left. `nil` when no OCR line matched.
    var sourceRect: CGRect?
    /// `true` when the vision model and OCR disagree, or no cross-check was
    /// possible — the window flags these so a misread equation isn't
    /// accepted by default.
    var needsReview: Bool
    var isIncluded: Bool

    init(
        id: UUID = UUID(),
        problemNumber: String? = nil,
        plainText: String,
        latex: String = "",
        sourceRect: CGRect? = nil,
        needsReview: Bool,
        isIncluded: Bool = true
    ) {
        self.id = id
        self.problemNumber = problemNumber
        self.plainText = plainText
        self.latex = latex
        self.sourceRect = sourceRect
        self.needsReview = needsReview
        self.isIncluded = isIncluded
    }
}

/// A line of text Vision recognized on the page.
nonisolated struct RecognizedPageLine: Equatable, Sendable {
    let text: String
    /// Normalized 0...1, origin at the top-left of the page image.
    let normalizedBounds: CGRect
}

/// One equation as transcribed by the vision model.
nonisolated struct ReadEquation: Equatable, Sendable {
    let problemNumber: String?
    let latex: String
    /// Plain-text form (`2*x + 3 = 11`) suitable for the solver and chat.
    let expression: String
}
