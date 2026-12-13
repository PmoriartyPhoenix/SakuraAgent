import Foundation

/// Finds the newest official Ollama release for macOS. A protocol so the
/// update check and installer can be tested without the network.
nonisolated protocol EmbeddedOllamaReleaseFetching: Sendable {
    /// The newest stable release, or `nil` when it can't be determined
    /// (offline, rate-limited, or no checksum published).
    func latestRelease() async -> EmbeddedOllamaRelease?
}

/// Asks GitHub's release API for the newest Ollama release. The API also
/// publishes each asset's SHA-256, which the installer then enforces. A
/// release without a published checksum is ignored (fail closed).
nonisolated struct GitHubEmbeddedOllamaReleaseFetcher: EmbeddedOllamaReleaseFetching {
    static let assetName = "ollama-darwin.tgz"
    private static let latestReleaseURL = URL(string: "https://api.github.com/repos/ollama/ollama/releases/latest")!

    private let session: URLSession

    init(session: URLSession = GitHubEmbeddedOllamaReleaseFetcher.shortTimeoutSession()) {
        self.session = session
    }

    func latestRelease() async -> EmbeddedOllamaRelease? {
        var request = URLRequest(url: Self.latestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return Self.parseRelease(from: data)
    }

    /// Pure parsing step, separated so it can be tested with sample JSON.
    static func parseRelease(from data: Data) -> EmbeddedOllamaRelease? {
        struct Asset: Decodable {
            let name: String
            let browserDownloadURL: URL
            let digest: String?
            enum CodingKeys: String, CodingKey { case name, digest, browserDownloadURL = "browser_download_url" }
        }
        struct Payload: Decodable {
            let tagName: String
            let assets: [Asset]
            enum CodingKeys: String, CodingKey { case assets, tagName = "tag_name" }
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data),
              let asset = payload.assets.first(where: { $0.name == assetName }),
              let digest = asset.digest, digest.hasPrefix("sha256:")
        else { return nil }
        let version = payload.tagName.hasPrefix("v") ? String(payload.tagName.dropFirst()) : payload.tagName
        let checksum = String(digest.dropFirst("sha256:".count)).lowercased()
        // Only a real 64-character hex digest is acceptable.
        guard checksum.count == 64, checksum.allSatisfy(\.isHexDigit) else { return nil }
        return EmbeddedOllamaRelease(version: version, downloadURL: asset.browserDownloadURL, sha256: checksum)
    }

    private static func shortTimeoutSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        return URLSession(configuration: configuration)
    }
}
