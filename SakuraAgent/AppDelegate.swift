import AppKit

/// Owns `SearxngServiceController` so its lifecycle can be tied to the
/// app's own via `applicationWillTerminate` — none of `SakuraAgentApp`'s
/// `Scene`s have a window-independent place to run a quit hook, and the
/// controller needs to outlive and be reachable regardless of which windows
/// are open. `SakuraAgentApp` reads `searxngService` from here rather than
/// owning its own `@State` copy, since the delegate (created by
/// `@NSApplicationDelegateAdaptor` before the App's scenes are built) is the
/// only thing guaranteed to exist for the whole app lifetime.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let searxngService = SearxngServiceController()

    func applicationWillTerminate(_ notification: Notification) {
        searxngService.stopSynchronously()
    }
}
