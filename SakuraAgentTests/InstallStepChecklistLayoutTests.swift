import Testing
@testable import SakuraAgent

struct InstallStepChecklistLayoutTests {
    private func steps(_ ids: [String]) -> [InstallStep] {
        ids.map { InstallStep(id: $0, title: $0) }
    }

    private func ids(_ steps: [InstallStep]) -> [String] { steps.map(\.id) }

    @Test func slowRowsSitAtTheBottomOfBothColumnsAndTheUpdateCheckEndsTheRightOne() {
        let all = steps([
            "checkHomebrew", "fetchDictionaryData", "checkForOllamaUpdates", "checkOllamaInstalled",
            "installSympy", "checkOllamaRunning", "checkSearxngInstalled", "checkRequiredModels",
        ])
        let columns = InstallStepChecklistView.twoColumns(
            of: all,
            longRunningStepIDs: StartupChecklistLayout.longRunningStepIDs,
            lastStepID: StartupChecklistLayout.lastStepID
        )

        #expect(ids(columns.left) == ["checkHomebrew", "checkOllamaInstalled", "fetchDictionaryData", "installSympy"])
        #expect(ids(columns.right) == ["checkOllamaRunning", "checkRequiredModels", "checkSearxngInstalled", "checkForOllamaUpdates"])
        #expect(columns.right.last?.id == "checkForOllamaUpdates")
    }

    @Test func everyStepAppearsExactlyOnce() {
        let all = steps(["a", "b", "c", "slow1", "slow2", "last"])
        let columns = InstallStepChecklistView.twoColumns(of: all, longRunningStepIDs: ["slow1", "slow2"], lastStepID: "last")
        #expect(Set(ids(columns.left + columns.right)) == Set(ids(all)))
        #expect(columns.left.count + columns.right.count == all.count)
    }

    @Test func aMissingLastStepAndNoSlowStepsStillSplitsEvenly() {
        let columns = InstallStepChecklistView.twoColumns(of: steps(["a", "b", "c"]), longRunningStepIDs: [], lastStepID: "nope")
        #expect(ids(columns.left) == ["a", "b"])
        #expect(ids(columns.right) == ["c"])
    }

    @Test func emptyChecklistGivesTwoEmptyColumns() {
        let columns = InstallStepChecklistView.twoColumns(of: [], longRunningStepIDs: [], lastStepID: nil)
        #expect(columns.left.isEmpty && columns.right.isEmpty)
    }
}
