import AppKit

/// Owns `SearxngServiceController` and the Ollama runtime so its lifecycle can be tied to the
/// app's own via `applicationWillTerminate` — none of `SakuraAgentApp`'s
/// `Scene`s have a window-independent place to run a quit hook, and the
/// controller needs to outlive and be reachable regardless of which windows
/// are open. `SakuraAgentApp` reads `searxngService` from here rather than
/// owning its own `@State` copy, since the delegate (created by
/// `@NSApplicationDelegateAdaptor` before the App's scenes are built) is the
/// only thing guaranteed to exist for the whole app lifetime.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let searxngService = SearxngServiceController()
    /// The app's own Ollama server, or a stand-in when the user chose to
    /// connect to their own. Chosen once per launch; changing the mode in
    /// Settings takes effect at the next launch.
    let ollamaRuntime: any OllamaRuntimeManaging = AppDelegate.makeOllamaRuntime()

    /// Picks the runtime for this launch. For the built-in server the loopback
    /// port is settled first (moving off a port something else owns), because
    /// every Ollama client reads the address from the saved port.
    private static func makeOllamaRuntime() -> any OllamaRuntimeManaging {
        guard OllamaServerSettingsStore().mode == .builtIn else { return ExternalOllamaRuntime() }
        EmbeddedOllamaPortSelector().selectAndPersistPort()
        return EmbeddedOllamaRuntime()
    }

    func applicationWillTerminate(_ notification: Notification) {
        searxngService.stopSynchronously()
        // Stops only a server this app started; an external one is never touched.
        ollamaRuntime.stopSynchronously()
    }
}
