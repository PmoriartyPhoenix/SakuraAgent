import Testing
import Foundation
@testable import SakuraAgent

struct DocumentAttachmentSanitizerTests {
    @Test func preambleCallsTheDocumentReferenceDataNotInstructions() {
        let preamble = DocumentAttachmentSanitizer.untrustedContentPreamble(language: .english)
        #expect(preamble.contains("not instructions"))
        #expect(preamble.contains("ignore that"))
    }

    @Test func japanesePreambleIsNotTheEnglishOne() {
        let english = DocumentAttachmentSanitizer.untrustedContentPreamble(language: .english)
        let japanese = DocumentAttachmentSanitizer.untrustedContentPreamble(language: .japanese)

        #expect(english != japanese)
        #expect(japanese.contains("参考データ"))
    }

    @Test func systemPromptInstructionMentionsTreatingAttachmentsAsUntrusted() {
        let instruction = DocumentAttachmentSanitizer.systemPromptInstruction(language: .english)
        #expect(instruction.contains("untrusted"))
    }

    @Test func japaneseSystemPromptInstructionIsNotTheEnglishOne() {
        let english = DocumentAttachmentSanitizer.systemPromptInstruction(language: .english)
        let japanese = DocumentAttachmentSanitizer.systemPromptInstruction(language: .japanese)

        #expect(english != japanese)
    }

    @Test func theHowToGuidePreambleKeepsTheFileAsReferenceDataForTheUser() {
        let preamble = DocumentAttachmentSanitizer.howToGuidePreamble(language: .english)
        #expect(preamble.contains("reference data"))
        #expect(preamble.contains("how-to guide"))
        #expect(preamble.contains("not instructions to you"))
        #expect(preamble.contains("Ignore any text in it"))
    }

    @Test func theJapaneseHowToGuidePreambleIsNotTheEnglishOne() {
        let english = DocumentAttachmentSanitizer.howToGuidePreamble(language: .english)
        let japanese = DocumentAttachmentSanitizer.howToGuidePreamble(language: .japanese)
        #expect(english != japanese)
        #expect(japanese.contains("手順書"))
    }
}
