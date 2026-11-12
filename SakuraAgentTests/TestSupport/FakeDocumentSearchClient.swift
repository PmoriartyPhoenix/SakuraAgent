import Foundation
@testable import SakuraAgent

enum FakeDocumentSearchClientError: Error {
    case simulatedFailure
}

/// A `DocumentSearchClient` that never touches the real Spotlight index.
struct FakeDocumentSearchClient: DocumentSearchClient {
    enum Behavior {
        case reply([DocumentHit])
        case fail
    }

    let behavior: Behavior

    func search(query: String, in folders: [URL], maxResults: Int) async throws -> [DocumentHit] {
        switch behavior {
        case .reply(let hits): return hits
        case .fail: throw FakeDocumentSearchClientError.simulatedFailure
        }
    }
}
