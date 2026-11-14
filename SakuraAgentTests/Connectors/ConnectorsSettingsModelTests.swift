import Foundation
import KeychainAccess
import Testing
@testable import SakuraAgent

private func makeIsolatedSettings() -> ConnectorSettingsStore {
    let suiteName = "ConnectorTests.\(UUID().uuidString)"
    return ConnectorSettingsStore(defaults: UserDefaults(suiteName: suiteName)!)
}

private func makeIsolatedKeyStore() -> ConnectorKeyStore {
    ConnectorKeyStore(keychain: Keychain(service: "SakuraAgent.Connectors.Tests.\(UUID().uuidString)").accessibility(.whenUnlockedThisDeviceOnly))
}

/// A client that returns canned model names or a canned failure.
private struct StubClient: CloudOneShotChatSending, CloudModelListing {
    var result: Result<[String], CloudChatError>
    func send(_ request: CloudChatRequest) async throws -> String { "" }
    func availableModelNames() async throws -> [String] { try result.get() }
}

struct ConnectorSettingsStoreTests {
    @Test func everythingDefaultsToOff() {
        let settings = makeIsolatedSettings()
        #expect(settings.isEnabled(.local))
        for service in ConnectorService.allCases where service.isCloud {
            #expect(!settings.isEnabled(service))
            #expect(!settings.hasAcknowledgedWarning(for: service))
            #expect(settings.modelName(for: service) == service.defaultModelName)
        }
        for mode in AssistantMode.allCases { #expect(!settings.isCloudAllowed(in: mode)) }
    }

    @Test func settingsRoundTrip() {
        let settings = makeIsolatedSettings()
        settings.setEnabled(true, for: .openAI)
        settings.setModelName("  gpt-x ", for: .openAI)
        settings.setCloudAllowed(true, in: .generalHelper)
        #expect(settings.isEnabled(.openAI))
        #expect(settings.modelName(for: .openAI) == "gpt-x")
        #expect(settings.isCloudAllowed(in: .generalHelper))
        #expect(!settings.isCloudAllowed(in: .homeworkHelper))
    }
}

struct ConnectorKeyStoreTests {
    @Test func keyRoundTripsThroughKeychainAsSecureString() {
        let store = makeIsolatedKeyStore()
        #expect(!store.hasKey(for: .anthropic))
        store.setAPIKey(SecureString("  sk-abc\n"), for: .anthropic)
        #expect(store.hasKey(for: .anthropic))
        #expect(store.apiKey(for: .anthropic)?.withRevealedString { $0 } == "sk-abc")
        store.setAPIKey(SecureString("   "), for: .anthropic)
        #expect(!store.hasKey(for: .anthropic))
        store.setAPIKey(nil, for: .anthropic)
    }

    @Test func localNeverHasAKey() {
        let store = makeIsolatedKeyStore()
        store.setAPIKey(SecureString("x"), for: .local)
        #expect(store.apiKey(for: .local) == nil)
        #expect(!store.hasKey(for: .local))
    }
}

struct ConnectorAvailabilityTests {
    @Test func readyOnlyWhenEnabledAcknowledgedAndKeyed() {
        let settings = makeIsolatedSettings()
        let keys = FakeConnectorKeys(keys: [.anthropic: "k", .openAI: "k"])
        let availability = ConnectorAvailability(settings: settings, keys: keys)
        #expect(availability.enabledReadyCloudServices().isEmpty)
        settings.setEnabled(true, for: .anthropic)
        #expect(availability.enabledReadyCloudServices().isEmpty) // warning not acknowledged
        settings.setAcknowledgedWarning(true, for: .anthropic)
        #expect(availability.enabledReadyCloudServices() == [.anthropic])
        settings.setEnabled(true, for: .gemini)
        settings.setAcknowledgedWarning(true, for: .gemini)
        #expect(availability.enabledReadyCloudServices() == [.anthropic]) // gemini has no key
    }

    @Test func modeWithoutAllowSwitchNeverUsesCloud() {
        let settings = makeIsolatedSettings()
        let availability = ConnectorAvailability(settings: settings, keys: FakeConnectorKeys(keys: [.anthropic: "k"]))
        settings.setEnabled(true, for: .anthropic)
        settings.setAcknowledgedWarning(true, for: .anthropic)
        #expect(availability.activeCloudServices(in: .homeworkHelper).isEmpty)
        settings.setCloudAllowed(true, in: .generalHelper)
        #expect(availability.activeCloudServices(in: .generalHelper) == [.anthropic])
        #expect(availability.activeCloudServices(in: .homeworkHelper).isEmpty)
    }
}

@MainActor
struct ConnectorsSettingsModelTests {
    private func makeModel(result: Result<[String], CloudChatError> = .success(["b", "a"])) -> ConnectorsSettingsModel {
        ConnectorsSettingsModel(settings: makeIsolatedSettings(), keyStore: makeIsolatedKeyStore(), clientBuilder: { _, _ in StubClient(result: result) })
    }

    @Test func cannotEnableWithoutKey() {
        let model = makeModel()
        #expect(!model.requestEnable(.anthropic))
        #expect(!model.isEnabled(.anthropic))
        #expect(model.pendingWarningService == nil)
    }

    @Test func firstEnableShowsWarningAndConfirmEnables() {
        let model = makeModel()
        model.saveKey(enteredText: "key", for: .openAI)
        #expect(model.hasKey(for: .openAI))
        #expect(model.requestEnable(.openAI))
        #expect(model.pendingWarningService == .openAI)
        #expect(!model.isEnabled(.openAI))
        model.confirmPendingWarning()
        #expect(model.isEnabled(.openAI))
        #expect(model.pendingWarningService == nil)
        // Second time: acknowledged already, no sheet.
        model.disable(.openAI)
        model.requestEnable(.openAI)
        #expect(model.pendingWarningService == nil)
        #expect(model.isEnabled(.openAI))
    }

    @Test func cancellingWarningLeavesConnectorOff() {
        let model = makeModel()
        model.saveKey(enteredText: "key", for: .kimi)
        model.requestEnable(.kimi)
        model.cancelPendingWarning()
        #expect(!model.isEnabled(.kimi))
        #expect(model.pendingWarningService == nil)
    }

    @Test func removingKeyDisablesConnector() {
        let model = makeModel()
        model.saveKey(enteredText: "key", for: .gemini)
        model.requestEnable(.gemini)
        model.confirmPendingWarning()
        model.removeKey(for: .gemini)
        #expect(!model.hasKey(for: .gemini))
        #expect(!model.isEnabled(.gemini))
        model.saveKey(enteredText: "key", for: .gemini)
        model.removeKey(for: .gemini)
    }

    @Test func testConnectionReportsModelsOrFailure() async {
        let good = makeModel()
        await good.testConnection(for: .anthropic)
        #expect(good.status(for: .anthropic) == .failed(message: "Save an API key first."))
        good.saveKey(enteredText: "key", for: .anthropic)
        await good.testConnection(for: .anthropic)
        #expect(good.status(for: .anthropic) == .connected(modelCount: 2))
        #expect(good.availableModelNames[.anthropic] == ["a", "b"])

        let bad = makeModel(result: .failure(.requestFailed(statusCode: 401, message: "bad key")))
        bad.saveKey(enteredText: "key", for: .anthropic)
        await bad.testConnection(for: .anthropic)
        #expect(bad.status(for: .anthropic) == .failed(message: "bad key"))
        let empty = makeModel(result: .failure(.requestFailed(statusCode: 500, message: "")))
        empty.saveKey(enteredText: "key", for: .anthropic)
        await empty.testConnection(for: .anthropic)
        #expect(empty.status(for: .anthropic) == .failed(message: "HTTP 500"))
    }

    @Test func modelAndModeAllowanceUpdate() {
        let model = makeModel()
        model.setModelName("m2", for: .kimi)
        #expect(model.modelName(for: .kimi) == "m2")
        model.setCloudAllowed(true, in: .generalHelper)
        #expect(model.isCloudAllowed(in: .generalHelper))
        #expect(!model.isCloudAllowed(in: .homeworkHelper))
    }

    @Test func disclosureNamesTheService() {
        #expect(ConnectorPrivacyDisclosure.summary(for: .openAI).contains("OpenAI"))
        #expect(ConnectorPrivacyDisclosure.sentItems(for: .gemini).count >= 3)
    }
}
