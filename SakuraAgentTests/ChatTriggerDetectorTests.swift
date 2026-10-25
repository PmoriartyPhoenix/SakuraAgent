import Testing
import Foundation
@testable import SakuraAgent

struct ChatTriggerDetectorTests {
    @Test func wholePhraseMatchesLastResponseCaseInsensitively() {
        let match = ChatTriggerDetector.match("Convert To Japanese", triggers: ChatTrigger.builtIns)
        #expect(match == .lastResponse(.translateToJapanese))
    }

    @Test func romajiPhraseMatches() {
        let match = ChatTriggerDetector.match("nihongo honyaku", triggers: ChatTrigger.builtIns)
        #expect(match == .lastResponse(.translateToJapanese))
    }

    @Test func reverseDirectionMatches() {
        let match = ChatTriggerDetector.match("eigo onegaishimasu", triggers: ChatTrigger.builtIns)
        #expect(match == .lastResponse(.translateToEnglish))
    }

    @Test func phraseColonTextMatchesSpecificText() {
        let match = ChatTriggerDetector.match("convert to japanese: good morning", triggers: ChatTrigger.builtIns)
        #expect(match == .specificText(.translateToJapanese, text: "good morning"))
    }

    @Test func kanjiLookupPhraseMatches() {
        // Matching is a literal whole-phrase or `phrase:` prefix (see
        // `ChatTriggerDetector`'s header) — "what is the kanji for freedom"
        // isn't either of those, it's the bare phrase with ordinary prose
        // tacked on, which deliberately does *not* match (the colon is
        // what disambiguates "this is a command" from "this phrase just
        // happens to appear in a sentence").
        let match = ChatTriggerDetector.match("what is the kanji for", triggers: ChatTrigger.builtIns)
        #expect(match == .lastResponse(.kanjiLookup))
    }

    @Test func kanjiLookupWithColonMatchesSpecificText() {
        let match = ChatTriggerDetector.match("look up: 自由", triggers: ChatTrigger.builtIns)
        #expect(match == .specificText(.kanjiLookup, text: "自由"))
    }

    @Test func unrelatedTextDoesNotMatch() {
        #expect(ChatTriggerDetector.match("how do I say good morning", triggers: ChatTrigger.builtIns) == nil)
    }

    @Test func emptyTextDoesNotMatch() {
        #expect(ChatTriggerDetector.match("   ", triggers: ChatTrigger.builtIns) == nil)
    }

    @Test func colonWithNothingAfterDoesNotMatch() {
        #expect(ChatTriggerDetector.match("convert to japanese:", triggers: ChatTrigger.builtIns) == nil)
    }

    @Test func customTriggerPhraseMatchesAlongsideBuiltIns() {
        let custom = ChatTrigger(
            id: UUID(),
            phrases: ["make it formal"],
            action: ChatTriggerAction(summary: "Formalize", instruction: "Make the text more formal."),
            isBuiltIn: false,
            kind: .custom
        )
        let triggers = ChatTrigger.builtIns + [custom]
        #expect(ChatTriggerDetector.match("make it formal", triggers: triggers) == .lastResponse(custom))
        #expect(ChatTriggerDetector.match("make it formal: hey what's up", triggers: triggers) == .specificText(custom, text: "hey what's up"))
    }
}
