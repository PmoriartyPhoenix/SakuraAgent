import Testing
@testable import SakuraAgent

struct EnsembleSchedulerTests {
    private let scheduler = EnsembleScheduler(
        physicalMemoryBytes: 24_000_000_000,
        smallModelThresholdBytes: 6_000_000_000,
        budgetFractionOfMemory: 0.5
    ) // 12 GB parallel budget

    private func model(_ name: String, gigabytes: Double) -> InstalledModel {
        InstalledModel(name: name, sizeBytes: Int64(gigabytes * 1_000_000_000))
    }

    @Test func smallModelsRunTogetherInOneBatch() {
        let batches = scheduler.batches(for: [model("a", gigabytes: 2.5), model("b", gigabytes: 1.3)])
        #expect(batches.map { $0.map(\.name) } == [["a", "b"]])
    }

    @Test func smallModelsOverTheMemoryBudgetSplitIntoSequentialBatches() {
        let batches = scheduler.batches(for: [model("a", gigabytes: 5), model("b", gigabytes: 5), model("c", gigabytes: 5)])
        #expect(batches.map { $0.map(\.name) } == [["a", "b"], ["c"]])
    }

    @Test func aLargeModelRunsAloneAfterTheSmallOnes() {
        let batches = scheduler.batches(for: [model("big", gigabytes: 17), model("a", gigabytes: 2), model("b", gigabytes: 2)])
        #expect(batches.map { $0.map(\.name) } == [["a", "b"], ["big"]])
    }

    @Test func noModelsMeansNoBatches() {
        #expect(scheduler.batches(for: []).isEmpty)
    }
}
