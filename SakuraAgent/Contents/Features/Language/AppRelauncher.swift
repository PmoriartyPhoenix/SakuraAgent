import AppKit

/// Quits the app and opens it again, used when a setting (the language) only
/// takes full effect on a fresh launch.
enum AppRelauncher {
    /// Starts a helper that waits for this process to finish quitting and then
    /// opens the app again, and quits. Quitting goes through the normal
    /// terminate path, so the built-in Ollama server is stopped cleanly.
    @MainActor
    static func relaunch() {
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        // `$0` is the app's path, passed as an argument so it is never parsed as shell text.
        helper.arguments = ["-c", "sleep 1; /usr/bin/open -n \"$0\"", Bundle.main.bundlePath]
        try? helper.run()
        NSApplication.shared.terminate(nil)
    }
}
