import Foundation

/// Decides which cloud services may be used right now. A service is active
/// only if the user enabled it, confirmed its warning, stored a key, **and**
/// the current mode allows cloud. Pure given its inputs.
nonisolated struct ConnectorAvailability: Sendable {
    let settings: ConnectorSettingsStore
    let keys: any ConnectorKeyProviding

    init(settings: ConnectorSettingsStore = ConnectorSettingsStore(), keys: any ConnectorKeyProviding = ConnectorKeyStore()) {
        self.settings = settings
        self.keys = keys
    }

    /// Cloud services usable in `mode`, in `ConnectorService.allCases` order.
    func activeCloudServices(in mode: AssistantMode) -> [ConnectorService] {
        guard settings.isCloudAllowed(in: mode) else { return [] }
        return enabledReadyCloudServices()
    }

    /// Cloud services that are set up, regardless of mode — what the startup
    /// coverage check can count.
    func enabledReadyCloudServices() -> [ConnectorService] {
        ConnectorService.allCases.filter { service in
            service.isCloud
                && settings.isEnabled(service)
                && settings.hasAcknowledgedWarning(for: service)
                && keys.apiKey(for: service) != nil
        }
    }
}
