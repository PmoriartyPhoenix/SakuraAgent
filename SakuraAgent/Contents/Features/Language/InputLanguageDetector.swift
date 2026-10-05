import Foundation
import NaturalLanguage

/// Detects whether a piece of text is Japanese or English using Apple's
/// `NLLanguageRecognizer`, restricted to just those two languages (plan:
/// "restricted to { ja, en }, with a confidence threshold"). Short or
/// ambiguous input (emoji-only, "ok", mixed with no clear majority) returns
/// `nil` so the caller keeps whatever language is already active instead of
/// flapping on every short message.
nonisolated struct InputLanguageDetector {
    private let confidenceThreshold: Double
    private let minimumCharacterCount: Int

    init(confidenceThreshold: Double = 0.6, minimumCharacterCount: Int = 4) {
        self.confidenceThreshold = confidenceThreshold
        self.minimumCharacterCount = minimumCharacterCount
    }

    /// Returns the detected language, or `nil` if `text` is too short or the
    /// recognizer isn't confident enough between Japanese and English.
    func detectLanguage(in text: String) -> SupportedLanguage? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= minimumCharacterCount else { return nil }

        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.japanese, .english]
        recognizer.processString(trimmed)

        guard let dominant = recognizer.dominantLanguage else { return nil }
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
        guard let confidence = hypotheses[dominant], confidence >= confidenceThreshold else { return nil }

        switch dominant {
        case .japanese:
            return .japanese
        case .english:
            return .english
        default:
            return nil
        }
    }
}
