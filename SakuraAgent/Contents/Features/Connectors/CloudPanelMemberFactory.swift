import Foundation

/// Turns "which cloud services are active for this mode" into the panel
/// members and the optional cloud image reader. Pure given its inputs, so
/// the gating rules are testable without any network.
nonisolated struct CloudPanelMemberFactory: Sendable {
    let availability: ConnectorAvailability
    let settings: ConnectorSettingsStore
    let keys: any ConnectorKeyProviding
    let transport: any CloudHTTPTransport

    init(
        settings: ConnectorSettingsStore = ConnectorSettingsStore(),
        keys: any ConnectorKeyProviding = ConnectorKeyStore(),
        transport: any CloudHTTPTransport = URLSessionCloudHTTPTransport()
    ) {
        self.settings = settings
        self.keys = keys
        self.transport = transport
        self.availability = ConnectorAvailability(settings: settings, keys: keys)
    }

    /// One panel member per cloud service usable in `mode`. Empty when the
    /// mode doesn't allow cloud — nothing is ever built, so nothing is sent.
    func members(for mode: AssistantMode) -> [CloudPanelMember] {
        availability.activeCloudServices(in: mode).map { service in
            let modelName = settings.modelName(for: service)
            return CloudPanelMember(
                service: service,
                modelName: modelName,
                client: CloudPanelMemberClient(service: service, modelName: modelName, keys: keys, transport: transport)
            )
        }
    }

    /// The first active service whose strengths include vision, if any.
    func visionMember(for mode: AssistantMode) -> CloudVisionMember? {
        guard let service = availability.activeCloudServices(in: mode).first(where: { $0.coveredStrengths.contains(.vision) }) else { return nil }
        return CloudVisionMember(
            service: service,
            modelName: settings.modelName(for: service),
            describer: CloudImageDescriber(service: service, keys: keys, transport: transport)
        )
    }
}

extension CloudTransmission {
    /// What a finished turn sent, worked out from its notes: each cloud
    /// service once, flagged if its note was an image reading.
    static func derive(from notes: [EnsembleAgentNote]) -> [CloudTransmission] {
        var transmissions: [CloudTransmission] = []
        for note in notes where note.isCloud {
            let includesImage = note.kind == .vision
            if let existingIndex = transmissions.firstIndex(where: { $0.service == note.service }) {
                if includesImage && !transmissions[existingIndex].includedImage {
                    transmissions[existingIndex] = CloudTransmission(service: note.service, includedImage: true)
                }
            } else {
                transmissions.append(CloudTransmission(service: note.service, includedImage: includesImage))
            }
        }
        return transmissions
    }
}
