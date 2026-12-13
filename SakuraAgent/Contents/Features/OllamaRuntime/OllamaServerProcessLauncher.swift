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
        return FoundationOllamaServerProcessHandle(process: process)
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
        process.terminate()
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            kill(process.processIdentifier, SIGKILL)
            process.waitUntilExit()
        }
    }
}
