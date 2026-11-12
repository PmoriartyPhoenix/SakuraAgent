import Testing
@testable import SakuraAgent

struct EnsembleBriefBuilderTests {
    @Test func noNotesMeansAnEmptyBrief() {
        #expect(EnsembleBriefBuilder.build(notes: []).isEmpty)
    }

    @Test func eachNoteAppearsUnderItsTitle() {
        let brief = EnsembleBriefBuilder.build(notes: [
            EnsembleAgentNote(kind: .model, title: "qwen3:4b", text: "Answer A"),
            EnsembleAgentNote(kind: .math, title: "Python", text: "2+2 = 4"),
        ])
        #expect(brief.contains("[qwen3:4b]\nAnswer A"))
        #expect(brief.contains("[Python]\n2+2 = 4"))
        #expect(brief.contains("untrusted"))
    }

    @Test func longNotesAreCapped() {
        let long = String(repeating: "x", count: 5000)
        let brief = EnsembleBriefBuilder.build(notes: [EnsembleAgentNote(kind: .web, title: "Web search", text: long)])
        #expect(!brief.contains(String(repeating: "x", count: EnsembleBriefBuilder.maximumCharactersPerNote + 1)))
    }
}
