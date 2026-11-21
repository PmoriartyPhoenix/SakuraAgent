import Foundation

/// The installed models and the digest Ollama recorded for each, keyed by the
/// model's full name (`qwen3:8b`). Ollama's digest is the SHA-256 of the
/// model's registry manifest, so it changes exactly when the model does.
nonisolated protocol LocalModelDigestListing: Sendable {
    func localDigests() async -> [String: String]
}

/// The digest of the model's *current* manifest in Ollama's public registry;
/// `nil` when it can't be fetched (offline, unknown or non-registry model).
nonisolated protocol RegistryManifestDigestFetching: Sendable {
    func digest(forModel name: String) async -> String?
}

/// Tells which installed models have a newer version in the registry, by
/// comparing digests — a few hundred bytes per model, no downloads. This
/// replaces "re-pull everything and see what changes".
nonisolated struct ModelVersionChecker: Sendable {
    private let localDigests: any LocalModelDigestListing
    private let registry: any RegistryManifestDigestFetching

    init(
        localDigests: any LocalModelDigestListing = OllamaLocalDigestLister(),
        registry: any RegistryManifestDigestFetching = OllamaRegistryManifestDigestFetcher()
    ) {
        self.localDigests = localDigests
        self.registry = registry
    }

    /// The members of `modelNames` that are installed and whose registry
    /// version differs from the installed one, in the order given. Models that
    /// aren't installed are not "outdated" (the install flow handles them),
    /// and a model whose registry digest can't be read is left alone.
    func outdatedModelNames(among modelNames: [String]) async -> [String] {
        let installed = await localDigests.localDigests()
        var outdated: [String] = []
        for name in modelNames {
            guard let localDigest = installed[name], let remoteDigest = await registry.digest(forModel: name) else { continue }
            if remoteDigest != localDigest { outdated.append(name) }
        }
        return outdated
    }

    /// Splits `[namespace/]name[:tag]` into the registry path pieces, or `nil`
    /// for names this check doesn't handle (a different registry host, or
    /// anything that isn't a plain Ollama model reference).
    static func registryReference(for modelName: String) -> (repository: String, tag: String)? {
        let pattern = #"^(?:([a-z0-9][a-z0-9._-]*)/)?([a-z0-9][a-z0-9._-]*)(?::([A-Za-z0-9][A-Za-z0-9._-]*))?$"#
        guard
            let match = try? NSRegularExpression(pattern: pattern).firstMatch(in: modelName, range: NSRange(modelName.startIndex..., in: modelName)),
            let nameRange = Range(match.range(at: 2), in: modelName)
        else { return nil }
        let namespace = Range(match.range(at: 1), in: modelName).map { String(modelName[$0]) } ?? "library"
        // A dotted first segment is a registry host (`hf.co/...`), not a namespace.
        guard !namespace.contains(".") else { return nil }
        let tag = Range(match.range(at: 3), in: modelName).map { String(modelName[$0]) } ?? "latest"
        return ("\(namespace)/\(modelName[nameRange])", tag)
    }
}
