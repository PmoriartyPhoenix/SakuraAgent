import Testing
@testable import SakuraAgent

struct InstallStepChecklistTests {
    private func makeChecklist() -> InstallStepChecklist {
        InstallStepChecklist(steps: [
            InstallStep(id: "a", title: "Step A"),
            InstallStep(id: "b", title: "Step B"),
        ])
    }

    @Test func startSucceedFailCancelUpdateTheMatchingStep() {
        let checklist = makeChecklist()

        checklist.start("a")
        #expect(checklist.steps[0].state == .running)

        checklist.succeed("a")
        #expect(checklist.steps[0].state == .succeeded)

        checklist.fail("b", message: "boom")
        #expect(checklist.steps[1].state == .failed(message: "boom"))

        checklist.cancel("b")
        #expect(checklist.steps[1].state == .cancelled)
    }

    @Test func updatingUnknownIDIsANoOp() {
        let checklist = makeChecklist()
        checklist.start("does-not-exist")
        #expect(checklist.steps.map(\.state) == [.pending, .pending])
    }

    @Test func appendStepAddsNewRowOnce() {
        let checklist = makeChecklist()
        checklist.appendStep(id: "c", title: "Step C")
        checklist.appendStep(id: "c", title: "Step C (duplicate)")

        #expect(checklist.steps.count == 3)
        #expect(checklist.steps.last?.title == "Step C")
    }

    @Test func resetReturnsEveryStepToPending() {
        let checklist = makeChecklist()
        checklist.succeed("a")
        checklist.fail("b", message: "boom")

        checklist.reset()

        #expect(checklist.steps.allSatisfy { $0.state == .pending })
    }

    @Test func isCompleteOnlyWhenEveryStepSucceeded() {
        let checklist = makeChecklist()
        #expect(!checklist.isComplete)

        checklist.succeed("a")
        #expect(!checklist.isComplete)

        checklist.succeed("b")
        #expect(checklist.isComplete)
    }

    @Test func hasFailureDetectsAnyFailedStep() {
        let checklist = makeChecklist()
        #expect(!checklist.hasFailure)

        checklist.fail("a", message: "boom")
        #expect(checklist.hasFailure)
    }
}
