import Foundation
import ManifoldKit
import SwiftUI
import Testing
@testable import SakuraAgent

private struct StubInstalledModelLister: InstalledModelListing {
    let models: [InstalledModel]
    func installedModels() async -> [InstalledModel] { models }
}

private struct StubMemberClient: PanelMemberClient {
    let reply: String?
    func answer(question: String, modelName: String, language: SupportedLanguage) async -> String? { reply }
}

private struct StubDescriber: ImageDescribing {
    let description: String?
    func describe(images: [Data], question: String, modelName: String, language: SupportedLanguage) async -> String? { description }
}

private func makeSettings() -> ConnectorSettingsStore {
    ConnectorSettingsStore(defaults: UserDefaults(suiteName: "CloudPanelTests.\(UUID().uuidString)")!)
}

@MainActor
struct CloudPanelIntegrationTests {
    private func makePanel(installed: [InstalledModel] = []) -> EnsemblePanel {
        EnsemblePanel(
            router: LocalModelRouter(client: FakeRouterInferenceClient(behavior: .reply(#"{"model":"x","reason":"r","needs_web":false}"#)), catalog: ModelCapabilityCatalog(entries: [])),
            modelLister: StubInstalledModelLister(models: installed),
            memberClient: StubMemberClient(reply: nil),
            mathExtractor: MathExpressionExtractor(client: FakeMathExpressionExtractionInferenceClient(behavior: .fail)),
            imageDescriber: StubDescriber(description: nil),
            catalog: ModelCapabilityCatalog(entries: [])
        )
    }

    /// A plain one-line question is "simple": the planner caps the panel at one
    /// model, and the local slot is filled first, so no cloud member joins. A
    /// question with a freshness cue is not simple, so the cloud member gets a slot.
    private static let questionThatNeedsTheFullPanel = "what is the latest news about space"

    @Test func cloudMemberJoinsPanelWithServiceAndTransmission() async throws {
        let member = CloudPanelMember(service: .anthropic, modelName: "claude-x", client: StubMemberClient(reply: "cloud says hi"))
        let result = await makePanel().run(
            question: Self.questionThatNeedsTheFullPanel, mode: .generalHelper, language: .english, answeringModelName: nil,
            webSearch: nil, reporter: EnsembleStatusReporter(), cloudMembers: [member]
        )
        #expect(result.notes.count == 1)
        let note = try #require(result.notes.first)
        #expect(note.service == .anthropic)
        #expect(note.isCloud)
        #expect(result.cloudTransmissions == [CloudTransmission(service: .anthropic, includedImage: false)])
        #expect(result.brief.contains("cloud says hi"))
    }

    @Test func allLocalTurnReportsNoCloudTransmissions() async {
        let result = await makePanel().run(question: "q", mode: .generalHelper, language: .english, answeringModelName: nil, webSearch: { _ in "web" }, reporter: EnsembleStatusReporter())
        #expect(result.cloudTransmissions.isEmpty)
        #expect(result.notes.allSatisfy { !$0.isCloud })
    }

    @Test func failedCloudMemberContributesNothing() async {
        let member = CloudPanelMember(service: .openAI, modelName: "m", client: StubMemberClient(reply: nil))
        let result = await makePanel().run(question: "q", mode: .generalHelper, language: .english, answeringModelName: nil, webSearch: nil, reporter: EnsembleStatusReporter(), cloudMembers: [member])
        #expect(result.notes.isEmpty)
        #expect(result.cloudTransmissions.isEmpty)
    }

    @Test func imageGoesToCloudOnlyWhenNoLocalVisionModelAndCloudVisionGiven() async {
        let vision = CloudVisionMember(service: .gemini, modelName: "gemini-x", describer: StubDescriber(description: "A cherry tree. Pink."))
        let image = [Data([1, 2, 3])]
        let withCloud = await makePanel().run(
            question: "what is this", mode: .generalHelper, language: .english, answeringModelName: nil,
            webSearch: nil, reporter: EnsembleStatusReporter(), imageAttachments: image, cloudVision: vision
        )
        #expect(withCloud.notes.first?.kind == .vision)
        #expect(withCloud.notes.first?.service == .gemini)
        #expect(withCloud.cloudTransmissions == [CloudTransmission(service: .gemini, includedImage: true)])

        let withoutCloud = await makePanel().run(
            question: "what is this", mode: .generalHelper, language: .english, answeringModelName: nil,
            webSearch: nil, reporter: EnsembleStatusReporter(), imageAttachments: image
        )
        #expect(withoutCloud.notes.first?.service == .local)
        #expect(withoutCloud.cloudTransmissions.isEmpty)
    }

    @Test func localVisionModelIsPreferredOverCloud() async {
        let catalog = ModelCapabilityCatalog(entries: [ModelCapabilityEntry(modelName: "eyes", strengths: [.vision], isRouterCandidate: false)])
        let panel = EnsemblePanel(
            router: LocalModelRouter(client: FakeRouterInferenceClient(behavior: .reply(#"{"model":"x","reason":"r","needs_web":false}"#)), catalog: catalog),
            modelLister: StubInstalledModelLister(models: [InstalledModel(name: "eyes", sizeBytes: 1)]),
            memberClient: StubMemberClient(reply: nil),
            mathExtractor: MathExpressionExtractor(client: FakeMathExpressionExtractionInferenceClient(behavior: .fail)),
            imageDescriber: StubDescriber(description: "local description"),
            catalog: catalog
        )
        let vision = CloudVisionMember(service: .gemini, modelName: "g", describer: StubDescriber(description: "cloud description"))
        let result = await panel.run(question: "q", mode: .generalHelper, language: .english, answeringModelName: nil, webSearch: nil, reporter: EnsembleStatusReporter(), imageAttachments: [Data([1])], cloudVision: vision)
        #expect(result.notes.first?.service == .local)
        #expect(result.cloudTransmissions.isEmpty)
    }

    @Test func factoryBuildsNothingForModeWithoutCloudAllowance() {
        let settings = makeSettings()
        let factory = CloudPanelMemberFactory(settings: settings, keys: FakeConnectorKeys(keys: [.anthropic: "k", .gemini: "k"]))
        for service in [ConnectorService.anthropic, .gemini] {
            settings.setEnabled(true, for: service)
            settings.setAcknowledgedWarning(true, for: service)
        }
        #expect(factory.members(for: .homeworkHelper).isEmpty)
        #expect(factory.visionMember(for: .homeworkHelper) == nil)

        settings.setCloudAllowed(true, in: .homeworkHelper)
        #expect(factory.members(for: .homeworkHelper).map(\.service) == [.anthropic, .gemini])
        #expect(factory.visionMember(for: .homeworkHelper)?.service == .anthropic)
        #expect(factory.members(for: .generalHelper).isEmpty)
    }

    @Test func visionMemberSkipsServicesWithoutVision() {
        let settings = makeSettings()
        let factory = CloudPanelMemberFactory(settings: settings, keys: FakeConnectorKeys(keys: [.kimi: "k"]))
        settings.setEnabled(true, for: .kimi)
        settings.setAcknowledgedWarning(true, for: .kimi)
        settings.setCloudAllowed(true, in: .generalHelper)
        #expect(factory.members(for: .generalHelper).map(\.service) == [.kimi])
        #expect(factory.visionMember(for: .generalHelper) == nil)
    }

    @Test func deriveFromNotesListsEachServiceOnceAndFlagsImages() {
        let notes = [
            EnsembleAgentNote(kind: .model, title: "a", text: "t", service: .openAI),
            EnsembleAgentNote(kind: .model, title: "local", text: "t"),
            EnsembleAgentNote(kind: .vision, title: "o", text: "t", service: .openAI),
            EnsembleAgentNote(kind: .model, title: "k", text: "t", service: .kimi),
        ]
        let derived = CloudTransmission.derive(from: notes)
        #expect(derived == [CloudTransmission(service: .openAI, includedImage: true), CloudTransmission(service: .kimi, includedImage: false)])
        #expect(CloudTransmission.derive(from: [EnsembleAgentNote(kind: .web, title: "w", text: "t")]).isEmpty)
        #expect(CloudTransmissionSummaryView.summaryText(for: derived).contains("OpenAI: question + image"))
    }

    @Test func panelDisplayMessageNamesCloudService() {
        let notes = [EnsembleAgentNote(kind: .model, title: "claude-x", text: "hi", service: .anthropic)]
        let message = ChatMessage(role: .assistant, content: "answer", sessionID: UUID())
        let displayed = PanelChatView<EmptyView>.displayMessage(message, isStreaming: false, panelNotes: notes)
        let thinking = displayed.contentParts.compactMap { part -> String? in
            if case .thinking(let text, _) = part { return text }
            return nil
        }
        #expect(thinking.first?.contains("[Anthropic] claude-x: hi") == true)
    }
}
