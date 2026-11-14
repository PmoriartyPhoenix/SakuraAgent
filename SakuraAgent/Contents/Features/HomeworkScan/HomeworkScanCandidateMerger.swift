import Foundation

/// Combines what the vision model read with what OCR found, so each
/// equation is either confirmed by two independent readers or flagged for
/// the user to check. Pure — no I/O.
nonisolated enum HomeworkScanCandidateMerger {
    /// Similarity (0...1) below which an equation is flagged for review.
    static let reviewThreshold = 0.6
    /// Similarity below which an OCR line isn't considered the same
    /// equation at all (so no highlight box is drawn for it).
    static let matchThreshold = 0.4

    /// - Parameters:
    ///   - modelEquations: what the vision model transcribed; `nil` or empty
    ///     means no model was available or it failed.
    ///   - ocrLines: Vision's recognized lines.
    static func merge(modelEquations: [ReadEquation]?, ocrLines: [RecognizedPageLine]) -> [ScannedEquationCandidate] {
        if let modelEquations, !modelEquations.isEmpty {
            return modelEquations.map { equation in
                let reading = equation.expression.isEmpty ? equation.latex : equation.expression
                let best = bestMatch(for: reading, in: ocrLines)
                let similarity = best?.similarity ?? 0
                return ScannedEquationCandidate(
                    problemNumber: equation.problemNumber,
                    plainText: reading,
                    latex: equation.latex,
                    sourceRect: similarity >= matchThreshold ? best?.line.normalizedBounds : nil,
                    // With no OCR text at all there's nothing to cross-check against.
                    needsReview: ocrLines.isEmpty || similarity < reviewThreshold
                )
            }
        }

        // No model reading: fall back to OCR lines that look like math, run
        // through the notation converter. Nothing cross-checks them.
        return ocrLines
            .filter { looksLikeMath($0.text) }
            .map { line in
                ScannedEquationCandidate(
                    plainText: MathNotationConverter.convert(line.text),
                    latex: "",
                    sourceRect: line.normalizedBounds,
                    needsReview: true
                )
            }
    }

    static func looksLikeMath(_ text: String) -> Bool {
        let hasDigit = text.contains { $0.isNumber }
        let hasOperator = text.contains { "=+-*/^×÷−<>".contains($0) }
        return (hasDigit && hasOperator) || MathNotationDetector.detects(text)
    }

    /// Strips whitespace and maps look-alike operators so "2 × 3" and
    /// "2*3" compare equal.
    static func normalized(_ text: String) -> String {
        var result = text.lowercased()
        for (from, to) in [("×", "*"), ("÷", "/"), ("−", "-"), ("\\cdot", "*"), ("\\times", "*"), ("\\", ""), ("{", ""), ("}", "")] {
            result = result.replacingOccurrences(of: from, with: to)
        }
        return result.filter { !$0.isWhitespace }
    }

    /// Dice coefficient over the longest common subsequence: 1.0 identical,
    /// 0.0 nothing in common.
    static func similarity(_ lhs: String, _ rhs: String) -> Double {
        let a = Array(normalized(lhs))
        let b = Array(normalized(rhs))
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        var previous = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            var current = [Int](repeating: 0, count: b.count + 1)
            for j in 1...b.count {
                current[j] = a[i - 1] == b[j - 1] ? previous[j - 1] + 1 : max(previous[j], current[j - 1])
            }
            previous = current
        }
        return 2.0 * Double(previous[b.count]) / Double(a.count + b.count)
    }

    private static func bestMatch(for reading: String, in lines: [RecognizedPageLine]) -> (line: RecognizedPageLine, similarity: Double)? {
        lines
            .map { (line: $0, similarity: similarity(reading, $0.text)) }
            .max { $0.similarity < $1.similarity }
    }
}

/// Formats the accepted candidates as the numbered lines inserted into the
/// chat input.
nonisolated enum HomeworkScanInsertFormatter {
    static func format(_ candidates: [ScannedEquationCandidate]) -> String {
        candidates
            .filter { $0.isIncluded && !$0.plainText.trimmingCharacters(in: .whitespaces).isEmpty }
            .enumerated()
            .map { index, candidate in
                let label = candidate.problemNumber?.isEmpty == false ? candidate.problemNumber! : String(index + 1)
                return "\(label)) \(candidate.plainText.trimmingCharacters(in: .whitespacesAndNewlines))"
            }
            .joined(separator: "\n")
    }
}
