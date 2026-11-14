import Foundation
import KeychainAccess

nonisolated protocol ConnectorKeyProviding: Sendable {
    func apiKey(for service: ConnectorService) -> SecureString?
}

/// Stores each provider's API key in the macOS Keychain (never UserDefaults,
/// never logged). Items are `whenUnlockedThisDeviceOnly`: readable only
/// while the Mac is unlocked, and excluded from backups and other devices.
/// Callers should hold a key only as long as one request needs it.
nonisolated struct ConnectorKeyStore: ConnectorKeyProviding, @unchecked Sendable {
    private let keychain: Keychain

    init(keychain: Keychain = Keychain(service: "SakuraAgent.Connectors").accessibility(.whenUnlockedThisDeviceOnly)) {
        self.keychain = keychain
    }

    /// Reads the key as raw bytes (never a `String`) straight into a
    /// `SecureString`, wiping the temporary `Data` afterwards.
    func apiKey(for service: ConnectorService) -> SecureString? {
        guard service.isCloud, var keyData = try? keychain.getData(service.rawValue), !keyData.isEmpty else { return nil }
        return SecureString(wiping: &keyData)
    }

    func hasKey(for service: ConnectorService) -> Bool {
        service.isCloud && ((try? keychain.contains(service.rawValue)) ?? false)
    }

    /// An empty or whitespace-only value removes the stored key.
    func setAPIKey(_ apiKey: SecureString?, for service: ConnectorService) {
        guard service.isCloud else { return }
        guard let trimmed = apiKey?.trimmedNonEmptyCopy() else {
            try? keychain.remove(service.rawValue)
            return
        }
        // The Data handed to the Keychain is wiped as soon as it is stored.
        var keyData = trimmed.withRevealedBytes { Data($0) }
        defer { keyData.resetBytes(in: 0..<keyData.count) }
        try? keychain.set(keyData, key: service.rawValue)
    }
}
