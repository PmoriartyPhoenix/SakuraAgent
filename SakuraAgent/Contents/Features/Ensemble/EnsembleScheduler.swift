import Foundation

/// An installed Ollama model and how big it is on disk (a good-enough proxy
/// for how much memory it needs once loaded).
nonisolated struct InstalledModel: Equatable, Sendable {
    let name: String
    let sizeBytes: Int64
}

/// Decides *how* the Ensemble panel's models run, never *which* models run
/// (that's the router's job). Small models are packed into batches that run
/// at the same time while their combined size stays inside a memory budget;
/// every large model gets a batch of its own, after the small ones, so
/// nothing else shares memory with it. Batches themselves run one after
/// another. Ollama still queues anything that doesn't fit, so this is a
/// performance optimization, not a safety requirement.
nonisolated struct EnsembleScheduler: Sendable {
    /// Models at or under this size count as "small".
    let smallModelThresholdBytes: Int64
    /// Largest combined size of one parallel batch.
    let parallelBatchBudgetBytes: Int64

    init(
        physicalMemoryBytes: UInt64 = ProcessInfo.processInfo.physicalMemory,
        smallModelThresholdBytes: Int64 = 6_000_000_000,
        budgetFractionOfMemory: Double = 0.6
    ) {
        self.smallModelThresholdBytes = smallModelThresholdBytes
        self.parallelBatchBudgetBytes = Int64(Double(physicalMemoryBytes) * budgetFractionOfMemory)
    }

    func batches(for models: [InstalledModel]) -> [[InstalledModel]] {
        let smallModels = models.filter { $0.sizeBytes <= smallModelThresholdBytes }
        let largeModels = models.filter { $0.sizeBytes > smallModelThresholdBytes }

        var batches: [[InstalledModel]] = []
        var currentBatch: [InstalledModel] = []
        var currentBatchBytes: Int64 = 0
        for model in smallModels {
            if !currentBatch.isEmpty, currentBatchBytes + model.sizeBytes > parallelBatchBudgetBytes {
                batches.append(currentBatch)
                currentBatch = []
                currentBatchBytes = 0
            }
            currentBatch.append(model)
            currentBatchBytes += model.sizeBytes
        }
        if !currentBatch.isEmpty { batches.append(currentBatch) }
        batches.append(contentsOf: largeModels.map { [$0] })
        return batches
    }
}
