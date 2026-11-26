import Foundation

/// How one tested item came out.
nonisolated enum StatusCheckOutcome: Equatable, Sendable {
    case ok
    /// Working, but with something worth knowing (busy, rate-limited, off).
    case warning
    case failed

    var symbol: String {
        switch self {
        case .ok: return "✓"
        case .warning: return "⚠"
        case .failed: return "✗"
        }
    }
}

/// One thing the status check tested, in the order it was tested.
nonisolated struct StatusCheckStep: Equatable, Sendable, Identifiable {
    /// Unique per check (cloud steps name their service), so it can double as the id.
    let title: String
    let outcome: StatusCheckOutcome
    let detail: String
    /// `.local` unless the step contacted a cloud provider; the UI badges cloud steps.
    var service: ConnectorService = .local

    var id: String { title }
    var line: String { "\(outcome.symbol) \(detail)" }
}

/// Everything a status check can ask the outside world. A seam so the check's
/// decisions are testable without Ollama, the network or a cloud key.
nonisolated protocol StatusCheckProbing: Sendable {
    /// Names of the models installed in Ollama; `nil` when Ollama can't be reached.
    func installedLocalModels() async -> [String]?
    /// Names of the models Ollama currently holds in memory; `nil` when it can't be reached.
    func loadedLocalModels() async -> [String]?
    /// Asks the provider for its model list (the same harmless request the Connectors "Test"
    /// button makes — no chat content is sent) and returns how many models it reported.
    func cloudModelCount(for service: ConnectorService) async throws -> Int
    func isInternetReachable() async -> Bool
    /// Whether the app's own web search engine answers its health request.
    func searchEngineResponds() async -> Bool
}

/// Runs the "status check" chat trigger: tests the local models, every cloud
/// connector that is set up, the internet, and web search — reporting each
/// step as it finishes so the thinking view can list them live.
nonisolated struct StatusCheckRunner: Sendable {
    private let probe: any StatusCheckProbing

    init(probe: any StatusCheckProbing) {
        self.probe = probe
    }

    /// - Parameters:
    ///   - includesChatActivityStep: `false` when the model runs the check itself, mid-reply.
    ///   - isChatBusy: the main model is answering (or the panel is working) right now.
    ///   - cloudServices: set-up cloud connectors to test (never includes `.local`).
    ///   - isWebSearchAllowedInMode: web search is switched on for the current mode.
    ///   - onStep: called as each step finishes, before the next one starts.
    func run(
        includesChatActivityStep: Bool = true,
        isChatBusy: Bool,
        cloudServices: [ConnectorService],
        isWebSearchAllowedInMode: Bool,
        onStep: @Sendable (StatusCheckStep) async -> Void
    ) async -> [StatusCheckStep] {
        var steps: [StatusCheckStep] = []
        func record(_ step: StatusCheckStep) async {
            steps.append(step)
            await onStep(step)
        }

        // 1. Is the chat model already working on something? Skipped when the
        // check is run by the model itself mid-reply, where the answer is always "yes".
        if includesChatActivityStep { await record(StatusCheckStep(
            title: String(localized: "Chat model activity"),
            outcome: isChatBusy ? .warning : .ok,
            detail: isChatBusy
                ? String(localized: "Busy — it is answering a message right now")
                : String(localized: "Idle and ready for a message")
        )) }

        // 2–3. The local Ollama server, then the models it has installed.
        let installed = await probe.installedLocalModels()
        await record(StatusCheckStep(
            title: String(localized: "Local server (Ollama)"),
            outcome: installed == nil ? .failed : .ok,
            detail: installed == nil
                ? String(localized: "Not reachable — Ollama may not be running")
                : String(localized: "Reachable on this Mac")
        ))
        if let installed {
            await record(StatusCheckStep(
                title: String(localized: "Local models installed"),
                outcome: installed.isEmpty ? .failed : .ok,
                detail: installed.isEmpty
                    ? String(localized: "None installed")
                    : String(localized: "\(installed.count) installed: \(installed.prefix(6).joined(separator: ", "))")
            ))
            // 4. Which of them are loaded (ready to answer now) versus cold.
            let loaded = await probe.loadedLocalModels() ?? []
            await record(StatusCheckStep(
                title: String(localized: "Local models in memory"),
                outcome: .ok,
                detail: loaded.isEmpty
                    ? String(localized: "None loaded yet — the first reply will take a moment to start")
                    : String(localized: "Loaded and ready: \(loaded.joined(separator: ", "))")
            ))
        }

        // 5. Each cloud connector that is set up. Only a model-list request is
        // sent; nothing from the conversation leaves this Mac.
        for service in cloudServices where service.isCloud {
            await record(await cloudStep(for: service))
        }
        if cloudServices.isEmpty {
            await record(StatusCheckStep(
                title: String(localized: "Cloud models"),
                outcome: .ok,
                detail: String(localized: "None in use — everything stays on this Mac")
            ))
        }

        // 6–7. The internet, then the search engine that depends on it.
        let isOnline = await probe.isInternetReachable()
        await record(StatusCheckStep(
            title: String(localized: "Internet connection"),
            outcome: isOnline ? .ok : .failed,
            detail: isOnline ? String(localized: "Online") : String(localized: "No connection — web search and cloud models won't work")
        ))
        let searchResponds = await probe.searchEngineResponds()
        await record(StatusCheckStep(
            title: String(localized: "Web search engine"),
            outcome: searchResponds ? (isWebSearchAllowedInMode ? .ok : .warning) : .failed,
            detail: searchResponds
                ? (isWebSearchAllowedInMode ? String(localized: "Running and ready") : String(localized: "Running, but switched off in this mode"))
                : String(localized: "Not responding")
        ))
        return steps
    }

    /// One cloud provider: told apart as unreachable (no connectivity), busy
    /// (rate-limited or overloaded), or rejecting the key — each is a
    /// different fix for the user.
    private func cloudStep(for service: ConnectorService) async -> StatusCheckStep {
        let title = String(localized: "Cloud: \(service.displayName)")
        do {
            let modelCount = try await probe.cloudModelCount(for: service)
            return StatusCheckStep(title: title, outcome: .ok, detail: String(localized: "Reachable, \(modelCount) models available"), service: service)
        } catch let error as CloudChatError {
            return StatusCheckStep(title: title, outcome: Self.outcome(for: error), detail: Self.detail(for: error), service: service)
        } catch {
            return StatusCheckStep(
                title: title,
                outcome: .failed,
                detail: String(localized: "Can't connect — check your internet connection"),
                service: service
            )
        }
    }

    private static func outcome(for error: CloudChatError) -> StatusCheckOutcome {
        guard case .requestFailed(let statusCode, _) = error else { return .failed }
        return statusCode == 429 || statusCode == 503 || statusCode == 529 ? .warning : .failed
    }

    private static func detail(for error: CloudChatError) -> String {
        switch error {
        case .requestFailed(let statusCode, _):
            switch statusCode {
            case 401, 403: return String(localized: "Reachable, but the API key was rejected")
            case 429: return String(localized: "Busy — the provider is rate-limiting requests")
            case 503, 529: return String(localized: "Busy — the provider is overloaded right now")
            case 0: return String(localized: "Can't connect — check your internet connection")
            default: return String(localized: "Reachable, but it returned an error (HTTP \(statusCode))")
            }
        case .unreadableResponse:
            return String(localized: "Reachable, but its reply couldn't be read")
        }
    }

    /// One line for the whole check.
    static func summary(of steps: [StatusCheckStep]) -> (outcome: StatusCheckOutcome, text: String) {
        let failedCount = steps.filter { $0.outcome == .failed }.count
        let warningCount = steps.filter { $0.outcome == .warning }.count
        if failedCount > 0 {
            return (.failed, String(localized: "\(failedCount) of \(steps.count) checks failed"))
        }
        if warningCount > 0 {
            return (.warning, String(localized: "Working, with \(warningCount) to note"))
        }
        return (.ok, String(localized: "Everything checked is working"))
    }
}

extension StatusCheckRunner {
    /// The finished check as plain text for a model to relay: one line per step, then the verdict.
    static func modelText(for steps: [StatusCheckStep]) -> String {
        let lines = steps.map { "\($0.line) — \($0.title)" }
        return (lines + [summary(of: steps).text]).joined(separator: "\n")
    }
}

/// The most recent finished status check, kept so "status check results" can
/// show it again without testing everything a second time.
@MainActor
final class StatusCheckHistory {
    var lastSteps: [StatusCheckStep]?
}
