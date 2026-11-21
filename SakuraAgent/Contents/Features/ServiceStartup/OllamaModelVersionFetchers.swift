import Foundation
import CryptoKit

/// Reads each installed model's digest from the local Ollama's `/api/tags`.
/// Empty on any failure — the version check then reports nothing outdated.
nonisolated struct OllamaLocalDigestLister: LocalModelDigestListing {
    private let baseURL: URL
    private let urlSession: URLSession

    init(baseURL: URL = OllamaServerSettingsStore().baseURL, timeout: TimeInterval = 5) {
        self.baseURL = baseURL
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        self.urlSession = URLSession(configuration: configuration)
    }

    func localDigests() async -> [String: String] {
        guard let (data, response) = try? await urlSession.data(from: baseURL.appendingPathComponent("api/tags")),
              let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode)
        else { return [:] }
        return Self.parse(data)
    }

    static func parse(_ data: Data) -> [String: String] {
        struct TagsResponse: Decodable {
            struct Entry: Decodable { let name: String; let digest: String }
            let models: [Entry]
        }
        guard let decoded = try? JSONDecoder().decode(TagsResponse.self, from: data) else { return [:] }
        return Dictionary(decoded.models.map { ($0.name, $0.digest) }, uniquingKeysWith: { first, _ in first })
    }
}

/// Fetches a model's manifest from Ollama's public registry and returns its
/// SHA-256 — which is exactly the digest the local Ollama records for it.
nonisolated struct OllamaRegistryManifestDigestFetcher: RegistryManifestDigestFetching {
    private let registryBaseURL: URL
    private let urlSession: URLSession

    init(registryBaseURL: URL = URL(string: "https://registry.ollama.ai/v2")!, timeout: TimeInterval = 10) {
        self.registryBaseURL = registryBaseURL
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        self.urlSession = URLSession(configuration: configuration)
    }

    func digest(forModel name: String) async -> String? {
        guard let reference = ModelVersionChecker.registryReference(for: name) else { return nil }
        var request = URLRequest(url: registryBaseURL.appendingPathComponent("\(reference.repository)/manifests/\(reference.tag)"))
        request.setValue("application/vnd.docker.distribution.manifest.v2+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await urlSession.data(for: request),
              let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200
        else { return nil }
        return Self.sha256Hex(of: data)
    }

    static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
