import Foundation
import Observation

/// What the Settings pane shows next to a connector's Test button.
nonisolated enum ConnectorConnectionStatus: Equatable, Sendable {
    case notTested
    case testing
    case connected(modelCount: Int)
    case failed(message: String)
}

/// The text shown before a connector is enabled: exactly what leaves this Mac.
enum ConnectorPrivacyDisclosure {
    static func sentItems(for service: ConnectorService) -> [String] {
        [
            String(localized: "The text of your messages and the conversation so far."),
            String(localized: "Images you attach, and pages you scan, when the mode allows cloud."),
            String(localized: "Web search results and notes from other panel members that are bundled into a question."),
            String(localized: "Your API key, to \(service.displayName) only, to authenticate each request."),
        ]
    }

    static func summary(for service: ConnectorService) -> String {
        String(localized: "Turning on \(service.displayName) lets this app send data to \(service.displayName)'s servers, outside this Mac. Local models never do this. It is off in every mode until you allow it for that mode, and homework is a sensitive use — particularly for children's work.")
    }
}

/// Drives Settings → Connectors: stores keys (Keychain only), tests them,
/// and gates enabling behind the privacy warning. Keeps no key itself —
/// the key text typed into the field is converted to a `SecureString` and
/// handed straight to the Keychain.
@Observable
final class ConnectorsSettingsModel {
    typealias ClientBuilder = (ConnectorService, SecureString) -> (any CloudChatClientFactory.Client)?

    private(set) var statuses: [ConnectorService: ConnectorConnectionStatus] = [:]
    private(set) var availableModelNames: [ConnectorService: [String]] = [:]
    /// Set while the privacy warning sheet should be showing.
    var pendingWarningService: ConnectorService?
    /// Bumped on every change so views re-read the (non-observable) stores.
    private(set) var changeCounter = 0

    private let settings: ConnectorSettingsStore
    private let keyStore: ConnectorKeyStore
    private let clientBuilder: ClientBuilder

    init(
        settings: ConnectorSettingsStore = ConnectorSettingsStore(),
        keyStore: ConnectorKeyStore = ConnectorKeyStore(),
        clientBuilder: @escaping ClientBuilder = { CloudChatClientFactory.client(for: $0, apiKey: $1) }
    ) {
        self.settings = settings
        self.keyStore = keyStore
        self.clientBuilder = clientBuilder
    }

    func status(for service: ConnectorService) -> ConnectorConnectionStatus { statuses[service] ?? .notTested }
    func hasKey(for service: ConnectorService) -> Bool { _ = changeCounter; return keyStore.hasKey(for: service) }
    func isEnabled(_ service: ConnectorService) -> Bool { _ = changeCounter; return settings.isEnabled(service) }
    func modelName(for service: ConnectorService) -> String { _ = changeCounter; return settings.modelName(for: service) }
    func isCloudAllowed(in mode: AssistantMode) -> Bool { _ = changeCounter; return settings.isCloudAllowed(in: mode) }

    /// Converts the typed text to protected storage and saves it. The caller
    /// clears its text field right after this returns.
    func saveKey(enteredText: String, for service: ConnectorService) {
        keyStore.setAPIKey(SecureString(enteredText), for: service)
        statuses[service] = .notTested
        availableModelNames[service] = nil
        changeCounter += 1
    }

    /// Removing a key also turns the connector off — it can't work without one.
    func removeKey(for service: ConnectorService) {
        keyStore.setAPIKey(nil, for: service)
        settings.setEnabled(false, for: service)
        statuses[service] = .notTested
        availableModelNames[service] = nil
        changeCounter += 1
    }

    /// Lists the provider's models with the saved key; a bad key fails here.
    func testConnection(for service: ConnectorService) async {
        guard let key = keyStore.apiKey(for: service), let client = clientBuilder(service, key) else {
            statuses[service] = .failed(message: String(localized: "Save an API key first."))
            return
        }
        statuses[service] = .testing
        do {
            let names = try await client.availableModelNames()
            availableModelNames[service] = names.sorted()
            statuses[service] = .connected(modelCount: names.count)
        } catch let CloudChatError.requestFailed(statusCode, message) {
            statuses[service] = .failed(message: message.isEmpty ? "HTTP \(statusCode)" : message)
        } catch {
            statuses[service] = .failed(message: error.localizedDescription)
        }
    }

    func setModelName(_ name: String, for service: ConnectorService) {
        settings.setModelName(name, for: service)
        changeCounter += 1
    }

    /// Turning on goes through the privacy warning the first time. Returns
    /// `false` when it can't be turned on yet (no key).
    @discardableResult
    func requestEnable(_ service: ConnectorService) -> Bool {
        guard service.isCloud, keyStore.hasKey(for: service) else { return false }
        if settings.hasAcknowledgedWarning(for: service) {
            settings.setEnabled(true, for: service)
            changeCounter += 1
        } else {
            pendingWarningService = service
        }
        return true
    }

    func confirmPendingWarning() {
        guard let service = pendingWarningService else { return }
        settings.setAcknowledgedWarning(true, for: service)
        settings.setEnabled(true, for: service)
        pendingWarningService = nil
        changeCounter += 1
    }

    func cancelPendingWarning() { pendingWarningService = nil }

    func disable(_ service: ConnectorService) {
        settings.setEnabled(false, for: service)
        changeCounter += 1
    }

    func setCloudAllowed(_ allowed: Bool, in mode: AssistantMode) {
        settings.setCloudAllowed(allowed, in: mode)
        changeCounter += 1
    }
}
