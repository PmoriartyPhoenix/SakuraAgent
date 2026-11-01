import Foundation

nonisolated struct SafeBrowsingThreatMatch: Equatable, Sendable {
    var url: String
    var threatTypes: [String]
}

nonisolated struct SafeBrowsingLookupResult: Equatable, Sendable {
    var threats: [SafeBrowsingThreatMatch]
}

/// Narrow seam for "ask Safe Browsing about these URLs," so
/// `SafeBrowsingChecker` is testable without a real network request —
/// same shape as every other external-service seam in this app. `nil`
/// means the lookup itself failed (network error, bad response), never
/// used to mean "no threats found."
nonisolated protocol SafeBrowsingLookupClient: Sendable {
    func search(urls: [String], apiKey: String) async -> SafeBrowsingLookupResult?
}

nonisolated enum SafeBrowsingVerdict: Equatable, Sendable {
    case safe
    case unsafe(threatTypes: [String])
}

/// Checks a URL against Google Safe Browsing (v5 `urls.search`) before
/// this app ever opens it on its own — a page the model proposes
/// navigating to (`WebPointerOverlayController`), or an image-search
/// result's "open this page" link (`AllowedWebPageOpener`). Requires the
/// person's own API key (`SafeBrowsingAPIKeyStore`, set in Settings'
/// Web Search section).
///
/// `nil` from `check(_:)` means the lookup couldn't run at all — no API
/// key configured, or a network/parsing failure — and callers are
/// expected to fail *open* on `nil` (never block opening a page just
/// because the check itself didn't run) while failing *closed* only on
/// an explicit `.unsafe` verdict. This mirrors `PromptSafetyChecker`'s
/// own "nil is never silently treated as safe or unsafe" contract.
nonisolated struct SafeBrowsingChecker: Sendable {
    private let client: any SafeBrowsingLookupClient
    private let apiKeyStore: SafeBrowsingAPIKeyStore

    init(
        client: any SafeBrowsingLookupClient = GoogleSafeBrowsingLookupClient(),
        apiKeyStore: SafeBrowsingAPIKeyStore = SafeBrowsingAPIKeyStore()
    ) {
        self.client = client
        self.apiKeyStore = apiKeyStore
    }

    func check(_ url: URL) async -> SafeBrowsingVerdict? {
        guard let apiKey = apiKeyStore.apiKey, !apiKey.isEmpty else { return nil }
        guard let result = await client.search(urls: [url.absoluteString], apiKey: apiKey) else { return nil }
        guard !result.threats.isEmpty else { return .safe }
        let threatTypes = Array(Set(result.threats.flatMap(\.threatTypes))).sorted()
        return .unsafe(threatTypes: threatTypes)
    }
}
