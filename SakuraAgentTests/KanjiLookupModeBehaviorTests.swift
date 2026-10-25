import Testing
import Foundation
@testable import SakuraAgent

struct KanjiLookupModeBehaviorTests {
    @Test func generalHelperAnswersDirectly() {
        #expect(KanjiLookupModeBehavior.behavior(for: .generalHelper, lookupSubject: "freedom") == .answerDirectly)
    }

    @Test func websiteHelperAnswersDirectly() {
        #expect(KanjiLookupModeBehavior.behavior(for: .websiteHelper, lookupSubject: "freedom") == .answerDirectly)
    }

    @Test func homeworkHelperTeachesTheLookupMethodInstead() {
        let behavior = KanjiLookupModeBehavior.behavior(for: .homeworkHelper, lookupSubject: "freedom")
        guard case .teachLookupMethod(let prompt) = behavior else {
            Issue.record("expected .teachLookupMethod")
            return
        }
        #expect(prompt.contains("freedom"))
        #expect(prompt.localizedCaseInsensitiveContains("radical"))
        #expect(prompt.localizedCaseInsensitiveContains("stroke"))
    }
}
