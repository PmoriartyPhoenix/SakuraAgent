import Testing
@testable import SakuraAgent

struct ChecklistItemHoverGuidanceViewModelTests {
    @Test @MainActor func hoverRevealsAfterDelayElapses() {
        let viewModel = ChecklistItemHoverGuidanceViewModel()
        viewModel.beginHover(itemID: "step-0")
        #expect(viewModel.revealedItemID == nil)

        viewModel.completeHoverIfStillPending(itemID: "step-0")
        #expect(viewModel.revealedItemID == "step-0")
    }

    @Test @MainActor func endingHoverBeforeTheDelayElapsesCancelsTheReveal() {
        let viewModel = ChecklistItemHoverGuidanceViewModel()
        viewModel.beginHover(itemID: "step-0")
        viewModel.endHover(itemID: "step-0")

        viewModel.completeHoverIfStillPending(itemID: "step-0")
        #expect(viewModel.revealedItemID == nil)
    }

    @Test @MainActor func movingToADifferentItemBeforeTheDelayElapsesDoesNotRevealTheOldOne() {
        let viewModel = ChecklistItemHoverGuidanceViewModel()
        viewModel.beginHover(itemID: "step-0")
        viewModel.beginHover(itemID: "step-1")

        viewModel.completeHoverIfStillPending(itemID: "step-0")
        #expect(viewModel.revealedItemID == nil)

        viewModel.completeHoverIfStillPending(itemID: "step-1")
        #expect(viewModel.revealedItemID == "step-1")
    }

    @Test @MainActor func endingHoverDismissesAnAlreadyRevealedCard() {
        let viewModel = ChecklistItemHoverGuidanceViewModel()
        viewModel.beginHover(itemID: "step-0")
        viewModel.completeHoverIfStillPending(itemID: "step-0")

        viewModel.endHover(itemID: "step-0")
        #expect(viewModel.revealedItemID == nil)
    }

    @Test @MainActor func pinningRevealsImmediatelyWithoutWaitingForHover() {
        let viewModel = ChecklistItemHoverGuidanceViewModel()
        viewModel.pin(itemID: "step-0")
        #expect(viewModel.revealedItemID == "step-0")
        #expect(viewModel.isPinned)
    }

    @Test @MainActor func pinnedCardIgnoresHoverFromOtherItems() {
        let viewModel = ChecklistItemHoverGuidanceViewModel()
        viewModel.pin(itemID: "step-0")

        viewModel.beginHover(itemID: "step-1")
        viewModel.completeHoverIfStillPending(itemID: "step-1")

        #expect(viewModel.revealedItemID == "step-0")
    }

    @Test @MainActor func dismissClearsAPinnedCard() {
        let viewModel = ChecklistItemHoverGuidanceViewModel()
        viewModel.pin(itemID: "step-0")
        viewModel.dismiss()

        #expect(viewModel.revealedItemID == nil)
        #expect(!viewModel.isPinned)
    }
}
