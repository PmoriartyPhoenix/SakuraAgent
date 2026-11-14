import Foundation

/// A place a model can run: this Mac (Ollama) or one of the optional cloud
/// providers. Cloud connectors are discouraged by design (see `AGENTS.md`):
/// off by default, warned about, and always visibly marked.
nonisolated enum ConnectorService: String, CaseIterable, Identifiable, Sendable, Codable {
    case local
    case anthropic
    case openAI
    case gemini
    case kimi

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .local: return String(localized: "This Mac (Ollama)")
        case .anthropic: return "Anthropic"
        case .openAI: return "OpenAI"
        case .gemini: return "Google Gemini"
        case .kimi: return "Kimi (Moonshot)"
        }
    }

    /// Short label for badges.
    var shortName: String {
        switch self {
        case .local: return String(localized: "Local")
        case .anthropic: return "Anthropic"
        case .openAI: return "OpenAI"
        case .gemini: return "Gemini"
        case .kimi: return "Kimi"
        }
    }

    /// Neutral SF Symbols, not brand logos (logos would need a licensing
    /// review).
    var symbolName: String {
        switch self {
        case .local: return "desktopcomputer"
        case .anthropic: return "sparkle"
        case .openAI: return "hexagon"
        case .gemini: return "diamond"
        case .kimi: return "moon.stars"
        }
    }

    var isCloud: Bool { self != .local }

    /// API root for the provider (cloud only).
    var baseURL: URL? {
        switch self {
        case .local: return nil
        case .anthropic: return URL(string: "https://api.anthropic.com")
        case .openAI: return URL(string: "https://api.openai.com")
        case .gemini: return URL(string: "https://generativelanguage.googleapis.com")
        case .kimi: return URL(string: "https://api.moonshot.ai")
        }
    }

    /// A starting model name, editable in Settings — model names change
    /// faster than this app does, so the Connectors pane also lists what the
    /// provider reports after a successful Test.
    var defaultModelName: String {
        switch self {
        case .local: return ""
        case .anthropic: return "claude-sonnet-5"
        case .openAI: return "gpt-4o"
        case .gemini: return "gemini-2.5-flash"
        case .kimi: return "kimi-k2-0905-preview"
        }
    }

    /// Whether ManifoldKit's backends can run this provider as the main
    /// chat model. Gemini's OpenAI-compatible path doesn't match
    /// ManifoldKit's fixed URL builder, so it's panel/vision only.
    var supportsMainChatModel: Bool {
        switch self {
        case .anthropic, .openAI, .kimi: return true
        case .local, .gemini: return false
        }
    }

    /// What the provider's models can do, for the startup coverage check.
    var coveredStrengths: Set<ModelStrength> {
        switch self {
        case .local: return []
        case .anthropic, .openAI, .gemini: return [.general, .code, .reasoning, .vision]
        case .kimi: return [.general, .code, .reasoning]
        }
    }
}
