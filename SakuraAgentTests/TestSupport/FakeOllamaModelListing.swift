import Foundation
@testable import SakuraAgent

nonisolated enum FakeOllamaModelListingError: Error {
    case networkUnreachable
}

/// An `OllamaModelListing` that never makes a real HTTP call.
nonisolated struct FakeOllamaModelListing: OllamaModelListing {
    enum Behavior {
        case succeed(modelNames: [String])
        case fail
    }

    let behavior: Behavior

    func fetchModelNames(from baseURL: URL) async throws -> [String] {
        switch behavior {
        case .succeed(let modelNames):
            return modelNames
        case .fail:
            throw FakeOllamaModelListingError.networkUnreachable
        }
    }
}
