import Foundation

/// One step of getting the private search engine running. Shown as its own
/// progress circle on the splash screen and in Settings.
nonisolated enum SearxngSetupStage: CaseIterable, Sendable {
    case checkPython
    case downloadSource
    case extractSource
    case createEnvironment
    case installTools
    case installSearchEngine
    case prepareSettings
    case launch
    case waitForResponse

    var title: String {
        switch self {
        case .checkPython: return String(localized: "Check Python")
        case .downloadSource: return String(localized: "Download search engine")
        case .extractSource: return String(localized: "Unpack files")
        case .createEnvironment: return String(localized: "Create private environment")
        case .installTools: return String(localized: "Install build tools")
        case .installSearchEngine: return String(localized: "Install search engine")
        case .prepareSettings: return String(localized: "Prepare settings")
        case .launch: return String(localized: "Launch")
        case .waitForResponse: return String(localized: "Wait for it to respond")
        }
    }

    /// Rough typical duration, used only to animate a stage whose real
    /// progress can't be measured (a single external command). Never shown
    /// as a number.
    var expectedSeconds: Double {
        switch self {
        case .checkPython, .prepareSettings, .launch: return 1
        case .extractSource, .createEnvironment: return 5
        case .downloadSource: return 10
        case .installTools: return 20
        case .installSearchEngine: return 60
        case .waitForResponse: return 8
        }
    }

    /// The stages for a start of an already-installed engine.
    static let startStages: [SearxngSetupStage] = [.prepareSettings, .launch, .waitForResponse]
}

nonisolated enum SearxngStageStatus: Equatable, Sendable {
    case pending
    /// `measuredFraction` is real progress (0...1) when known; otherwise the
    /// ring is estimated from time since `startedAt`.
    case running(startedAt: Date, measuredFraction: Double?)
    case done
    case failed

    /// What the stage's ring should show right now (0...1).
    func fraction(at now: Date, expectedSeconds: Double) -> Double {
        switch self {
        case .pending, .failed: return 0
        case .done: return 1
        case .running(let startedAt, let measuredFraction):
            if let measuredFraction { return min(max(measuredFraction, 0), 1) }
            // Approaches but never reaches 1, so an overrun doesn't look finished.
            let elapsed = max(now.timeIntervalSince(startedAt), 0)
            return min(elapsed / max(expectedSeconds, 0.1), 0.95)
        }
    }
}
