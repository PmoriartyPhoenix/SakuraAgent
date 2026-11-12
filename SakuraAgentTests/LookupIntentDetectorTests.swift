import Testing
@testable import SakuraAgent

struct LookupIntentDetectorTests {
    private let detector = LookupIntentDetector()

    @Test func explicitLookupPhrasesAreDetected() {
        #expect(detector.detect(in: "Please look this up for me") == .explicitLookup)
        #expect(detector.detect(in: "can you search for cherry blossom festivals") == .explicitLookup)
        #expect(detector.detect(in: "桜の種類を調べて") == .explicitLookup)
    }

    @Test func explicitLookupWinsOverASuggestiveQuestion() {
        #expect(detector.detect(in: "look up what a sakura tree looks like") == .explicitLookup)
    }

    @Test func lookupFriendlyQuestionsAreSuggested() {
        #expect(detector.detect(in: "What does a sakura tree look like?") == .suggestsLookup)
        #expect(detector.detect(in: "recipe for miso soup") == .suggestsLookup)
        #expect(detector.detect(in: "How do I change my wallpaper?") == .suggestsLookup)
        #expect(detector.detect(in: "where is the nearest post office") == .suggestsLookup)
    }

    @Test func ordinaryChatHasNoLookupIntent() {
        #expect(detector.detect(in: "Thanks, that makes sense") == .none)
        #expect(detector.detect(in: "") == .none)
    }
}
