import Foundation
import ManifoldKit

/// Builds the ManifoldKit endpoint record for using a cloud service as the
/// *main chat* model. Pure, so the provider mapping is testable.
nonisolated enum CloudMainChatEndpointFactory {
    /// A fixed account in ManifoldKit's keychain namespace. Never persisted
    /// as an endpoint row on purpose: ManifoldKit's launch-time keychain
    /// sweep deletes accounts with no row, so a copy left behind by a crash
    /// is removed at the next launch.
    static func keychainAccount(for service: ConnectorService) -> String {
        "SakuraAgent.MainChat.\(service.rawValue)"
    }

    /// `nil` for services that can't be the main model (local, Gemini —
    /// ManifoldKit's fixed OpenAI-style URL builder doesn't fit Gemini's API).
    static func endpoint(for service: ConnectorService, modelName: String) -> APIEndpointRecord? {
        guard service.supportsMainChatModel, let baseURL = service.baseURL else { return nil }
        let provider: APIProvider
        switch service {
        case .anthropic: provider = .claude
        case .openAI: provider = .openAI
        // Kimi (Moonshot) speaks the OpenAI chat-completions protocol.
        case .kimi: provider = .custom
        case .local, .gemini: return nil
        }
        return APIEndpointRecord(
            name: "\(service.displayName) — \(modelName)",
            provider: provider,
            baseURL: baseURL.absoluteString,
            modelName: modelName,
            keychainAccount: keychainAccount(for: service)
        )
    }
}

/// Gives ManifoldKit's own keychain a copy of the key, only while a cloud
/// model is the active main model. (ManifoldKit's backends read their key by
/// keychain account; there is no way to hand them one in memory.)
nonisolated protocol MainChatKeyHandoff: Sendable {
    func handOff(_ key: SecureString, account: String) throws
    func remove(account: String)
}

nonisolated struct ManifoldKeychainKeyHandoff: MainChatKeyHandoff {
    func handOff(_ key: SecureString, account: String) throws {
        // Unavoidable String copy: ManifoldKit's KeychainService takes a
        // String. It lives only for this call.
        try key.withRevealedString { try KeychainService.store(key: $0, account: account) }
    }

    func remove(account: String) {
        try? KeychainService.delete(account: account)
    }
}
