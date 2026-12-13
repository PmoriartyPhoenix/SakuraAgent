import Foundation
import Testing
@testable import SakuraAgent

struct OllamaServerProcessLauncherTests {
    /// A stand-in "server" that starts a long-running child of its own, like Ollama's model runner,
    /// and writes the child's process ID to `childIDFile`.
    private func makeFakeServer(in folder: URL, childIDFile: URL) throws -> URL {
        let script = folder.appendingPathComponent("fake-server")
        let body = "#!/bin/sh\nsleep 300 &\necho $! > \"\(childIDFile.path)\"\nwait\n"
        try body.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return script
    }

    private func isAlive(_ processID: Int32) -> Bool {
        kill(processID, 0) == 0
    }

    @Test func stoppingTheServerAlsoStopsTheProcessItStarted() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("launcher-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let childIDFile = folder.appendingPathComponent("child.pid")
        let script = try makeFakeServer(in: folder, childIDFile: childIDFile)

        let handle = try FoundationOllamaServerProcessLauncher().launch(program: script, environment: [:], logFile: folder.appendingPathComponent("server.log"))
        // Wait for the fake server to start its child.
        var childID: Int32?
        for _ in 0..<100 {
            if let text = try? String(contentsOf: childIDFile, encoding: .utf8), let value = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                childID = value
                break
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        let runningChildID = try #require(childID)
        #expect(handle.isRunning)
        #expect(isAlive(runningChildID))

        handle.terminateAndWait(timeout: 2)

        #expect(!handle.isRunning)
        // The child is gone (it may take a moment to be reaped).
        var childStillAlive = true
        for _ in 0..<40 {
            childStillAlive = isAlive(runningChildID)
            if !childStillAlive { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(!childStillAlive)
    }
}
