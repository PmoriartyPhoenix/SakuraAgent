import ManifoldKit

/// Decides how long an Ollama model may sit idle before ManifoldKit's
/// `InferenceService` unloads it (plan's Phase 2 memory plan: "`qwen3.6:27b`
/// is far larger than the others... loaded on demand rather than kept
/// resident"; Phase 8: "unload idle 8B models first under memory
/// pressure").
///
/// `InferenceService.keepAlivePolicy` is a single app-wide setting, not
/// per-model — there's no way to keep two different idle timeouts in
/// effect for two different models at once through this API. So this
/// policy is re-applied by `ChatRuntimeCoordinator` every time the active
/// model changes, keyed off *which* model just became active: the heavy
/// model gets a short timeout (free memory quickly once idle); everything
/// else stays resident (`.never` auto-unload) for fast follow-up replies.
///
/// This manages *this app's own* single active backend's residency. It
/// does not — and cannot, through this API — keep two separate models
/// (say, a router model and an answer model) loaded in the same Ollama
/// server at once; that's `OLLAMA_MAX_LOADED_MODELS` and Ollama's own
/// default keep-alive, server-side, outside this app's control (see
/// `Docs/Decisions/Phase8-Main-UI-Integration.md`).
nonisolated struct OllamaModelResidencyPolicy {
    /// Models too large to leave resident by default.
    static let heavyModelNames: Set<String> = ["qwen3.6:27b"]

    static func keepAlivePolicy(forModelName modelName: String) -> KeepAlivePolicy {
        guard heavyModelNames.contains(modelName) else { return .never }
        return KeepAlivePolicy(idleTimeout: 60, evictOnMemoryWarning: true)
    }
}
