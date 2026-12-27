import Foundation

/// The archive steps a runtime install needs besides downloading. A protocol so the installer is tested with a fake.
nonisolated protocol RuntimeArchiveTooling: Sendable {
    /// Lowercase hex SHA-256 of the file.
    func sha256(of file: URL) throws -> String
    /// The path of every entry in a `.tar.gz`, without unpacking it.
    func entryPaths(of archive: URL) async throws -> [String]
    /// Unpacks a `.tar.gz` into `directory`, dropping the single top folder every entry sits in.
    func extract(archive: URL, into directory: URL) async throws
}

nonisolated enum RuntimeArchiveToolError: Error, Equatable {
    case toolFailed(status: Int32)
}

/// The real tools: streaming SHA-256 and the system `tar` (fixed path, fixed arguments, no shell).
nonisolated struct SystemRuntimeArchiveTools: RuntimeArchiveTooling {
    func sha256(of file: URL) throws -> String {
        try SystemEmbeddedOllamaArchiveTools().sha256(of: file)
    }

    func entryPaths(of archive: URL) async throws -> [String] {
        let output = try await runTar(["-tzf", archive.path])
        return output.split(whereSeparator: \.isNewline).map(String.init)
    }

    func extract(archive: URL, into directory: URL) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        _ = try await runTar(["-xzf", archive.path, "-C", directory.path, "--strip-components", "1"])
    }

    private func runTar(_ arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global().async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
                process.arguments = arguments
                let output = Pipe()
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                do {
                    try process.run()
                    // Read before waiting: a long listing fills the pipe and would otherwise block tar.
                    let data = output.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    guard process.terminationStatus == 0 else { throw RuntimeArchiveToolError.toolFailed(status: process.terminationStatus) }
                    continuation.resume(returning: String(decoding: data, as: UTF8.self))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}

/// Decides whether an archive is safe to unpack: every entry stays inside the folder it is unpacked to.
nonisolated enum RuntimeArchiveSafety {
    static func isSafe(entryPaths: [String]) -> Bool {
        guard !entryPaths.isEmpty else { return false }
        return entryPaths.allSatisfy { path in
            !path.hasPrefix("/") && !path.hasPrefix("~") && !path.split(separator: "/").contains("..") && !path.contains("\0")
        }
    }
}
