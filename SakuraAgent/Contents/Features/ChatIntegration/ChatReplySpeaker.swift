import AVFoundation
import Foundation
import Markdown

/// Speaks assistant replies aloud when Read Aloud is enabled in Settings
/// (`ReadAloudSettingsStore`), via `AVSpeechSynthesizer`.
///
/// `@MainActor` rather than conforming to any ManifoldVoice protocol —
/// SakuraAgent doesn't otherwise depend on that package (its own
/// `SFSpeechRecognitionEngine` rolls speech recognition directly against
/// `Speech`/`AVFoundation` too), so this does the same for synthesis rather
/// than pulling in a whole additional module for one `AVSpeechSynthesizer`
/// wrapper.
@MainActor
final class ChatReplySpeaker {
    private let synthesizer = AVSpeechSynthesizer()

    /// Speaks `markdownText`, replacing anything already being spoken —
    /// mirrors `AppleSpeechSynthesizer`'s "replace mode" default so a new
    /// reply never queues behind (or talks over) a previous one.
    ///
    /// - Parameter language: the reply's own language (detected per-message
    ///   by `ReadAloudPostGenerationTask` via `InputLanguageDetector`, not
    ///   just whichever language the UI happens to be set to) — SakuraAgent
    ///   replies in both English and Japanese, and a voice picked for the
    ///   wrong one reads the text in a mangled accent instead of switching.
    func speak(markdownText: String, language: SupportedLanguage) {
        let plainText = PlainTextExtractor.plainText(markdown: markdownText)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !plainText.isEmpty else { return }
        stop()
        let utterance = AVSpeechUtterance(string: plainText)
        utterance.voice = Self.bestAvailableVoice(forLanguageCode: language.rawValue)
        synthesizer.speak(utterance)
    }

    func stop() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    /// `AVSpeechSynthesisVoice(language:)` resolves to the robotic compact
    /// default (e.g. `com.apple.voice.compact.en-US.Samantha`). This instead
    /// prefers the modern Siri-family voices (`com.apple.voice.*` — the same
    /// personas offered under System Settings > Siri's voice picker) at the
    /// highest installed quality tier, matching `languageCode` ("en"/"ja",
    /// `SupportedLanguage.rawValue`) against each voice's primary subtag.
    private static func bestAvailableVoice(forLanguageCode languageCode: String) -> AVSpeechSynthesisVoice? {
        let allVoices = AVSpeechSynthesisVoice.speechVoices()
        let matching = allVoices.filter { primarySubtag($0.language) == languageCode.lowercased() }
        let pool = matching.isEmpty ? allVoices : matching
        return pool.max { score($0) < score($1) } ?? AVSpeechSynthesisVoice(language: languageCode)
    }

    /// `"en-US"` → `"en"`, so a device-installed `"ja-JP"` voice matches a
    /// plain `"ja"` language code.
    private static func primarySubtag(_ bcp47: String) -> String {
        bcp47.split(separator: "-").first.map(String.init)?.lowercased() ?? bcp47.lowercased()
    }

    private static func score(_ voice: AVSpeechSynthesisVoice) -> Int {
        var score = voice.quality.rawValue * 1000
        if voice.identifier.contains(".voice.") { score += 100 } // modern Siri family
        if voice.identifier.hasPrefix("com.apple.speech.synthesis.voice.") { score -= 500 } // legacy MacinTalk
        return score
    }
}

/// Flattens a `swift-markdown` tree down to speakable plain text. `Document`
/// itself isn't `PlainTextConvertibleMarkup` (only inline nodes and
/// inline-only containers like `Paragraph`/`Heading` are — see
/// `MarkdownPlanImporter`'s own use of `.plainText`), so reducing a whole
/// multi-block reply needs a walk rather than one property access. A newline
/// is inserted after each block element (paragraph, list item, heading, ...)
/// so, e.g., list items don't run together as one spoken sentence.
private struct PlainTextExtractor: MarkupWalker {
    private(set) var text = ""

    static func plainText(markdown: String) -> String {
        var extractor = PlainTextExtractor()
        extractor.visit(Document(parsing: markdown))
        return extractor.text
    }

    mutating func visitText(_ text: Markdown.Text) {
        self.text += text.plainText
    }

    mutating func visitInlineCode(_ inlineCode: InlineCode) {
        text += inlineCode.plainText
    }

    mutating func visitSoftBreak(_ softBreak: SoftBreak) {
        text += " "
    }

    mutating func visitLineBreak(_ lineBreak: LineBreak) {
        text += "\n"
    }

    mutating func defaultVisit(_ markup: Markup) {
        descendInto(markup)
        if markup is BlockMarkup, !text.hasSuffix("\n") {
            text += "\n"
        }
    }
}
