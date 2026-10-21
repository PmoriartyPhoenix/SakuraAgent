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

    /// Romanized Japanese words distinctive enough that they essentially
    /// never appear in ordinary English text — unlike actual Japanese
    /// script, plain Latin-letter romaji ("konnichiwa") gives
    /// `NLLanguageRecognizer` no script signal to work with at all, so a
    /// sentence like "Hello hello hello konnichiwa" reads to it as
    /// unambiguous English (three real English words outvoting one
    /// unrecognized token). Checked before the recognizer runs, and
    /// overrides it outright — presence alone is the signal, not a ratio
    /// against the rest of the sentence, since that's exactly the shape of
    /// "mostly English, one Japanese word dropped in" real input has.
    private static let romanizedJapaneseWords: Set<String> = [
        "konnichiwa", "konbanwa", "ohayou", "ohayo", "oyasumi", "oyasuminasai",
        "arigatou", "arigato", "sumimasen", "gomennasai", "gomen",
        "sayonara", "hajimemashite", "yoroshiku", "moshimoshi",
        "itadakimasu", "gochisousama", "otsukaresama", "ganbatte", "ganbare",
        "kawaii", "sugoi", "daijoubu", "wakarimasu", "wakarimashita",
        "nihongo", "nihon", "sensei", "senpai", "kouhai",
    ]

    private static func containsRomanizedJapaneseWord(_ text: String) -> Bool {
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter })
        return words.contains { romanizedJapaneseWords.contains(String($0)) }
    }

    /// Returns the detected language, or `nil` if `text` is too short or the
    /// recognizer isn't confident enough between Japanese and English.
    func detectLanguage(in text: String) -> SupportedLanguage? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= minimumCharacterCount else { return nil }

        if Self.containsRomanizedJapaneseWord(trimmed) {
            return .japanese
        }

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
