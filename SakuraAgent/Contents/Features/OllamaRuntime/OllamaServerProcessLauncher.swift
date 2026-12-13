import Foundation

/// A running server process, as far as the runtime needs to know.
nonisolated protocol OllamaServerProcessHandle: AnyObject, Sendable {
    var isRunning: Bool { get }
    /// Asks the process to quit, then force-kills it after `timeout`, and blocks until it's gone.
    func terminateAndWait(timeout: TimeInterval)
}

/// Starts the server program. A protocol so the runtime is tested without launching anything.
nonisolated protocol OllamaServerProcessLaunching: Sendable {
    func launch(program: URL, environment: [String: String], logFile: URL) throws -> any OllamaServerProcessHandle
}

/// Real launcher using `Foundation.Process` directly: quitting the app needs a
/// real process ID to signal and wait on, which the streaming `ProcessRunner`
/// doesn't expose (same reason `SearxngServiceController` does this).
nonisolated struct FoundationOllamaServerProcessLauncher: OllamaServerProcessLaunching {
    func launch(program: URL, environment: [String: String], logFile: URL) throws -> any OllamaServerProcessHandle {
        let process = Process()
        process.executableURL = program
        process.arguments = ["serve"]
        // Only the variables the runtime chose — nothing from the user's shell leaks in.
        process.environment = environment
        process.currentDirectoryURL = program.deletingLastPathComponent()

        // Server output goes to a log file for troubleshooting, not into the app's memory.
        try FileManager.default.createDirectory(at: logFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: logFile.path) {
            FileManager.default.createFile(atPath: logFile.path, contents: nil)
        }
        let logHandle = try FileHandle(forWritingTo: logFile)
        try logHandle.seekToEnd()
        process.standardOutput = logHandle
        process.standardError = logHandle
        process.standardInput = FileHandle.nullDevice

        // Files the server creates (models especially) must stay writable by the
        // group, so other users on this Mac can add to the shared models folder.
        // `umask` is per-process and copied at launch, so set it only around the launch.
        let previousUmask = umask(0o002)
        defer { umask(previousUmask) }
        try process.run()
        startOrphanWatchdog(serverProcessID: process.processIdentifier)
        return FoundationOllamaServerProcessHandle(process: process)
    }

    /// Makes sure the server never outlives the app. A normal quit stops it through
    /// `terminateAndWait`, but if the app is killed (a force quit, a crash, Xcode's Stop button) no
    /// quit code runs and the server would be left running in the background. This small helper
    /// watches the app's process ID and, the moment the app is gone, stops the server and its model
    /// runner. The IDs are passed as arguments so they are never parsed as shell text.
    private func startOrphanWatchdog(serverProcessID: Int32) {
        let watchdog = Process()
        watchdog.executableURL = URL(fileURLWithPath: "/bin/sh")
        watchdog.arguments = [
            "-c",
            "while kill -0 \"$0\" 2>/dev/null; do sleep 1; done; "
                + "pkill -TERM -P \"$1\" 2>/dev/null; kill -TERM \"$1\" 2>/dev/null; sleep 3; "
                + "pkill -KILL -P \"$1\" 2>/dev/null; kill -KILL \"$1\" 2>/dev/null",
            String(ProcessInfo.processInfo.processIdentifier),
            String(serverProcessID)
        ]
        watchdog.standardInput = FileHandle.nullDevice
        watchdog.standardOutput = FileHandle.nullDevice
        watchdog.standardError = FileHandle.nullDevice
        try? watchdog.run()
    }
}

nonisolated final class FoundationOllamaServerProcessHandle: OllamaServerProcessHandle, @unchecked Sendable {
    private let process: Process

    init(process: Process) {
        self.process = process
    }

    var isRunning: Bool { process.isRunning }

    func terminateAndWait(timeout: TimeInterval) {
        guard process.isRunning else { return }
        // The model runner the server starts is its child; ask it to stop first so it can't be left behind.
        Self.signalChildren(of: process.processIdentifier, signal: "-TERM")
        process.terminate()
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            kill(process.processIdentifier, SIGKILL)
            process.waitUntilExit()
        }
        // Anything the server left running (a runner that ignored the polite request) is stopped for good.
        Self.signalChildren(of: process.processIdentifier, signal: "-KILL")
    }

    /// Sends `signal` to every direct child of `parentProcessID` (`pkill -P`).
    private static func signalChildren(of parentProcessID: Int32, signal: String) {
        let pkill = Process()
        pkill.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        pkill.arguments = [signal, "-P", String(parentProcessID)]
        pkill.standardOutput = FileHandle.nullDevice
        pkill.standardError = FileHandle.nullDevice
        try? pkill.run()
        pkill.waitUntilExit()
    }
}
