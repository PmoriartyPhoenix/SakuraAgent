import Foundation
import ManifoldKit

/// Narrow seam over `ManifoldOllama.OllamaModelListService` so tests can
/// inject a fake instead of hitting a real server (see
/// `Docs/Decisions/Package-Choices.md`: ManifoldOllama's `/api/tags` call
/// doubles as the health check — there is no separate ping endpoint).
///
/// Returns model *names* rather than ManifoldOllama's `RemoteModelInfo`
/// (that's all `OllamaServiceHealthChecker` ever needs) so this protocol —
/// and everything that fakes it in tests — carries no dependency on the
/// `ManifoldOllama` module.
nonisolated protocol OllamaModelListing: Sendable {
    func fetchModelNames(from baseURL: URL) async throws -> [String]
}

/// Adapts `ManifoldOllama.OllamaModelListService` to `OllamaModelListing`.
/// All `ManifoldOllama` usage is confined to this one file.
///
/// Uses a short-timeout `URLSession` rather than `OllamaModelListService`'s
/// default (ManifoldKit's shared session, tuned for long-running chat
/// requests at 300s/600s) — a "is Ollama running" check needs to fail fast,
/// not wait minutes for a server that isn't there.
nonisolated struct ManifoldOllamaModelListingAdapter: OllamaModelListing {
    private let service: OllamaModelListService

    init(timeout: TimeInterval = 3) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        service = OllamaModelListService(urlSession: URLSession(configuration: configuration))
    }

    func fetchModelNames(from baseURL: URL) async throws -> [String] {
        try await service.fetchModels(from: baseURL).map(\.name)
    }
}

/// The outcome of checking whether Ollama is reachable and which models it has.
nonisolated enum OllamaHealthStatus: Equatable {
    case reachable(installedModelNames: [String])
    case unreachable
}

/// Checks whether the local Ollama server is up by asking it to list models.
/// A thrown error (connection refused, timeout) means Ollama is not running
/// or not reachable at `baseURL`.
nonisolated struct OllamaServiceHealthChecker {
    private let modelListing: any OllamaModelListing
    private let baseURL: URL

    init(modelListing: any OllamaModelListing = ManifoldOllamaModelListingAdapter(), baseURL: URL = URL(string: "http://localhost:11434")!) {
        self.modelListing = modelListing
        self.baseURL = baseURL
    }

    func checkHealth() async -> OllamaHealthStatus {
        do {
            let modelNames = try await modelListing.fetchModelNames(from: baseURL)
            return .reachable(installedModelNames: modelNames)
        } catch {
            return .unreachable
        }
    }
}
