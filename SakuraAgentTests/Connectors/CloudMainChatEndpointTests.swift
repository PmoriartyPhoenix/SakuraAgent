import Foundation
import ManifoldKit
import Testing
@testable import SakuraAgent

struct CloudMainChatEndpointTests {
    @Test func mapsEachServiceToItsManifoldProvider() throws {
        let claude = try #require(CloudMainChatEndpointFactory.endpoint(for: .anthropic, modelName: "claude-x"))
        #expect(claude.provider == .claude)
        #expect(claude.baseURL == "https://api.anthropic.com")
        #expect(claude.modelName == "claude-x")
        #expect(claude.keychainAccount == "SakuraAgent.MainChat.anthropic")

        let openAI = try #require(CloudMainChatEndpointFactory.endpoint(for: .openAI, modelName: "gpt-x"))
        #expect(openAI.provider == .openAI)

        let kimi = try #require(CloudMainChatEndpointFactory.endpoint(for: .kimi, modelName: "kimi-x"))
        #expect(kimi.provider == .custom)
        #expect(kimi.baseURL == "https://api.moonshot.ai")
    }

    @Test func localAndGeminiCannotBeTheMainModel() {
        #expect(CloudMainChatEndpointFactory.endpoint(for: .local, modelName: "m") == nil)
        #expect(CloudMainChatEndpointFactory.endpoint(for: .gemini, modelName: "m") == nil)
    }

    @Test func keychainAccountsAreDistinctPerService() {
        let accounts = ConnectorService.allCases.map(CloudMainChatEndpointFactory.keychainAccount(for:))
        #expect(Set(accounts).count == accounts.count)
    }

    @Test func keyHandoffStoresAndRemovesFromManifoldKeychain() throws {
        let account = "SakuraAgent.MainChat.tests.\(UUID().uuidString)"
        let handoff = ManifoldKeychainKeyHandoff()
        try handoff.handOff(SecureString("sk-handoff"), account: account)
        #expect(KeychainService.retrieve(account: account) == "sk-handoff")
        handoff.remove(account: account)
        #expect(KeychainService.retrieve(account: account) == nil)
    }
}
