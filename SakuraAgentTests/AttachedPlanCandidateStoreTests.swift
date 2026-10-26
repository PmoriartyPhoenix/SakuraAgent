import Foundation
import Testing
@testable import SakuraAgent

@MainActor
struct AttachedPlanCandidateStoreTests {
    private func makePlan(id: String = "plan-1") -> WebsitePlan {
        WebsitePlan(id: id, fileName: "plan.md", importDate: Date(), sections: [])
    }

    @Test func startsWithNoAttachmentOrImportedPlan() {
        let store = AttachedPlanCandidateStore()
        #expect(store.latestAttachment == nil)
        #expect(store.consumeImportedPlanEvent() == nil)
    }

    @Test func settingLatestAttachmentCanBeReadBack() {
        let store = AttachedPlanCandidateStore()
        store.setLatestAttachment(fileName: "steps.md", text: "- [ ] Step one")
        #expect(store.latestAttachment == AttachedDocument(fileName: "steps.md", text: "- [ ] Step one"))
    }

    @Test func clearingLatestAttachmentRemovesIt() {
        let store = AttachedPlanCandidateStore()
        store.setLatestAttachment(fileName: "steps.md", text: "- [ ] Step one")
        store.clearLatestAttachment()
        #expect(store.latestAttachment == nil)
    }

    @Test func settingANewAttachmentReplacesThePreviousOne() {
        let store = AttachedPlanCandidateStore()
        store.setLatestAttachment(fileName: "first.md", text: "first")
        store.setLatestAttachment(fileName: "second.md", text: "second")
        #expect(store.latestAttachment == AttachedDocument(fileName: "second.md", text: "second"))
    }

    @Test func publishingAPlanIsReturnedExactlyOnceByConsume() {
        let store = AttachedPlanCandidateStore()
        let plan = makePlan()
        store.publish(importedPlan: plan)

        #expect(store.consumeImportedPlanEvent() == plan)
        #expect(store.consumeImportedPlanEvent() == nil)
    }

    @Test func publishingTheSamePlanTwiceProducesADistinctEventEachTime() {
        // MainChatWindowView's onChange keys off the event's identity, not
        // the plan's own Equatable conformance, so re-importing the exact
        // same file twice in a row must still produce a change to react to.
        let store = AttachedPlanCandidateStore()
        let plan = makePlan()
        store.publish(importedPlan: plan)
        let firstEventID = store.importedPlanEvent?.id
        store.publish(importedPlan: plan)
        let secondEventID = store.importedPlanEvent?.id

        #expect(firstEventID != nil)
        #expect(secondEventID != nil)
        #expect(firstEventID != secondEventID)
    }
}
