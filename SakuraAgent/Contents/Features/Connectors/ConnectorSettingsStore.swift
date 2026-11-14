import Foundation

/// Non-secret connector settings (UserDefaults): which connectors are on,
/// which model each uses, and in which modes cloud may be used. Everything
/// defaults to **off**. API keys are never stored here — see
/// `ConnectorKeyStore`.
nonisolated struct ConnectorSettingsStore: @unchecked Sendable {
    private static let enabledPrefix = "SakuraAgent.Connector.Enabled."
    private static let modelPrefix = "SakuraAgent.Connector.Model."
    private static let acknowledgedPrefix = "SakuraAgent.Connector.WarningAcknowledged."
    private static let allowedModePrefix = "SakuraAgent.Connector.AllowedInMode."

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func isEnabled(_ service: ConnectorService) -> Bool {
        guard service.isCloud else { return true }
        return defaults.bool(forKey: Self.enabledPrefix + service.rawValue)
    }

    func setEnabled(_ isEnabled: Bool, for service: ConnectorService) {
        defaults.set(isEnabled, forKey: Self.enabledPrefix + service.rawValue)
    }

    func modelName(for service: ConnectorService) -> String {
        let stored = defaults.string(forKey: Self.modelPrefix + service.rawValue)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return stored?.isEmpty == false ? stored! : service.defaultModelName
    }

    func setModelName(_ name: String, for service: ConnectorService) {
        defaults.set(name.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.modelPrefix + service.rawValue)
    }

    /// Whether the user has confirmed the privacy warning for this service.
    func hasAcknowledgedWarning(for service: ConnectorService) -> Bool {
        defaults.bool(forKey: Self.acknowledgedPrefix + service.rawValue)
    }

    func setAcknowledgedWarning(_ acknowledged: Bool, for service: ConnectorService) {
        defaults.set(acknowledged, forKey: Self.acknowledgedPrefix + service.rawValue)
    }

    /// Whether cloud may be used at all in `mode`. Default off in every mode.
    func isCloudAllowed(in mode: AssistantMode) -> Bool {
        defaults.bool(forKey: Self.allowedModePrefix + mode.rawValue)
    }

    func setCloudAllowed(_ allowed: Bool, in mode: AssistantMode) {
        defaults.set(allowed, forKey: Self.allowedModePrefix + mode.rawValue)
    }
}
