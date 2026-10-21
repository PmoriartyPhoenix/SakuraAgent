import Testing
@testable import SakuraAgent

/// Detection corpus: Japanese, English, mixed, very short, and emoji-only
/// input, plus a direct check of the confidence-threshold gate — per the
/// plan's "detection corpus" test item. Confidence values below were
/// verified against the real `NLLanguageRecognizer` (constrained to ja/en,
/// it renormalizes to either ~1.0 confidence for one language or a `nil`
/// dominant language for signal-free text; it doesn't produce an
/// in-between "uncertain between ja/en" score in practice).
struct InputLanguageDetectorTests {
    private let detector = InputLanguageDetector()

    @Test func detectsEnglish() {
        let result = detector.detectLanguage(in: "This is a simple English sentence for testing language detection.")
        #expect(result == .english)
    }

    @Test func detectsJapanese() {
        let result = detector.detectLanguage(in: "これは言語検出のテストのための日本語の文章です。")
        #expect(result == .japanese)
    }

    @Test func mixedLanguageInputStillResolvesToOneLanguage() {
        // Mixed English/Japanese text; the recognizer picks a dominant
        // language rather than reporting a tie.
        let result = detector.detectLanguage(in: "Hello there, how are you today? 元気ですか")
        #expect(result == .english)
    }

    @Test func romanizedJapaneseWordOverridesAnOtherwiseEnglishSentence() {
        // "konnichiwa" in plain Latin letters gives NLLanguageRecognizer no
        // script signal at all — unassisted, it reads the three literal
        // English words as a clear English majority.
        let result = detector.detectLanguage(in: "Hello hello hello konnichiwa")
        #expect(result == .japanese)
    }

    @Test func romanizedJapaneseWordIsCaseInsensitiveAndPunctuationTolerant() {
        let result = detector.detectLanguage(in: "ARIGATOU! thank you")
        #expect(result == .japanese)
    }

    @Test func plainEnglishWithNoRomanizedWordsStillDetectsEnglish() {
        let result = detector.detectLanguage(in: "I said hi to my friend yesterday.")
        #expect(result == .english)
    }

    @Test func veryShortInputReturnsNilRegardlessOfConfidence() {
        // "ok" would otherwise score high confidence for English, but it's
        // below `minimumCharacterCount`, so the caller keeps the current
        // language instead of flapping on short replies.
        let result = detector.detectLanguage(in: "ok")
        #expect(result == nil)
    }

    @Test func emojiOnlyInputReturnsNil() {
        let result = detector.detectLanguage(in: "😀😀😀😀😀")
        #expect(result == nil)
    }

    @Test func confidenceBelowThresholdReturnsNil() {
        // An unreachably high threshold exercises the confidence gate
        // itself, independent of which input is passed.
        let strictDetector = InputLanguageDetector(confidenceThreshold: 1.5)
        let result = strictDetector.detectLanguage(in: "This is clearly English text.")
        #expect(result == nil)
    }
}
