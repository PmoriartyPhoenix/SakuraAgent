import Foundation
@testable import SakuraAgent
import ManifoldKit

enum FakeEmbeddingBackendError: Error {
    case simulatedFailure
}

/// An `EmbeddingBackend` that returns fixed vectors chosen by the test,
/// instead of a real `NLEmbedding` model — injected into
/// `DocumentPassageRanker` via its `embeddingBackendProvider`.
final class FakeEmbeddingBackend: EmbeddingBackend, @unchecked Sendable {
    let dimensions: Int
    var isModelLoaded: Bool { true }

    private let vectorForText: @Sendable (String) -> [Float]

    init(dimensions: Int = 2, vectorForText: @escaping @Sendable (String) -> [Float]) {
        self.dimensions = dimensions
        self.vectorForText = vectorForText
    }

    func loadModel(from url: URL) async throws {}
    func unloadModel() {}

    func embed(_ texts: [String]) async throws -> [[Float]] {
        texts.map(vectorForText)
    }
}
