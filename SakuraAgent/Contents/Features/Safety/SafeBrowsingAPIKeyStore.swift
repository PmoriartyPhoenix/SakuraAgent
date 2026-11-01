import Foundation
import KeychainAccess

/// Persists the Google Safe Browsing API key in the Keychain — the first
/// real use of `KeychainAccess` in this app (previously a declared
/// dependency with no call site; see `ThirdPartyAcknowledgment`'s
/// "Secure local credential storage" entry for it). A real third-party
/// API credential belongs in the Keychain, not `UserDefaults`, unlike
/// every other small settings value in this app.
nonisolated struct SafeBrowsingAPIKeyStore {
    private static let service = "SakuraAgent.SafeBrowsing"
    private static let key = "apiKey"

    private let keychain: Keychain

    init(keychain: Keychain = Keychain(service: SafeBrowsingAPIKeyStore.service)) {
        self.keychain = keychain
    }

    /// `nil` when nothing's been entered yet — callers treat that as
    /// "Safe Browsing disabled," not an error.
    var apiKey: String? {
        try? keychain.get(Self.key)
    }

    func setAPIKey(_ apiKey: String?) {
        let trimmed = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trimmed, !trimmed.isEmpty else {
            try? keychain.remove(Self.key)
            return
        }
        try? keychain.set(trimmed, key: Self.key)
    }
}
