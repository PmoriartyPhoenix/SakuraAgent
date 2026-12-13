import Foundation

nonisolated enum EmbeddedOllamaInstallError: Error, Equatable, LocalizedError {
    case notEnoughDiskSpace
    case checksumMismatch
    case programMissingFromArchive
    case signatureInvalid

    var errorDescription: String? {
        switch self {
        case .notEnoughDiskSpace: return appString("Not enough free disk space to install Ollama")
        case .checksumMismatch: return appString("The downloaded Ollama didn't match its published checksum, so it was discarded")
        case .programMissingFromArchive: return appString("The downloaded Ollama archive didn't contain the ollama program")
        case .signatureInvalid: return appString("The downloaded Ollama failed its code-signature check, so it was discarded")
        }
    }
}

/// Downloads an Ollama release, proves it is the file the publisher released
/// (SHA-256) and intact (code signature), and only then makes it the active
/// version. Anything that fails leaves the previously installed version
/// untouched, so an interrupted or tampered update never breaks a working install.
nonisolated struct EmbeddedOllamaInstaller: Sendable {
    private let paths: EmbeddedOllamaPaths
    private let downloader: any EmbeddedOllamaArchiveDownloading
    private let tools: any EmbeddedOllamaArchiveTooling
    private let hasSufficientDiskSpace: @Sendable () -> Bool

    init(
        paths: EmbeddedOllamaPaths = EmbeddedOllamaPaths(),
        downloader: any EmbeddedOllamaArchiveDownloading = URLSessionEmbeddedOllamaArchiveDownloader(),
        tools: any EmbeddedOllamaArchiveTooling = SystemEmbeddedOllamaArchiveTools(),
        hasSufficientDiskSpace: @escaping @Sendable () -> Bool = { DiskSpaceChecker.hasSufficientSpaceForModelPull() }
    ) {
        self.paths = paths
        self.downloader = downloader
        self.tools = tools
        self.hasSufficientDiskSpace = hasSufficientDiskSpace
    }

    /// Installs `release` and makes it the active version. `report` receives
    /// short human-readable progress lines for the install console.
    func install(_ release: EmbeddedOllamaRelease, report: @escaping @Sendable (OllamaInstallEvent) -> Void) async throws {
        let fileManager = FileManager.default
        guard hasSufficientDiskSpace() else { throw EmbeddedOllamaInstallError.notEnoughDiskSpace }
        try fileManager.createDirectory(at: paths.versionsDirectory, withIntermediateDirectories: true)

        report(.message(appString("Downloading Ollama \(release.version)…")))
        // The download is most of the work, so it fills the first 90% of the
        // bar; checking and unpacking fill the rest. Reported per whole percent.
        let progressStep = ProgressStepTracker(stepSize: 0.01)
        let archive = try await downloader.download(from: release.downloadURL) { fraction in
            if progressStep.percentIfCrossedNextStep(fraction) != nil {
                report(.progress(fraction * 0.9))
            }
        }
        report(.progress(0.9))
        defer { try? fileManager.removeItem(at: archive) }
        try Task.checkCancellation()

        report(.message(appString("Checking the download against its published checksum…")))
        guard try tools.sha256(of: archive).lowercased() == release.sha256.lowercased() else {
            throw EmbeddedOllamaInstallError.checksumMismatch
        }

        // Unpack beside the working copy; nothing is switched until it all checks out.
        let stagingDirectory = paths.versionsDirectory.appendingPathComponent("\(release.version).partial", isDirectory: true)
        try? fileManager.removeItem(at: stagingDirectory)
        do {
            report(.message(appString("Unpacking Ollama…")))
            try await tools.extract(archive: archive, into: stagingDirectory)
            let stagedProgram = stagingDirectory.appendingPathComponent("ollama")
            guard fileManager.fileExists(atPath: stagedProgram.path) else { throw EmbeddedOllamaInstallError.programMissingFromArchive }
            try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stagedProgram.path)

            report(.message(appString("Checking Ollama's code signature…")))
            do {
                try await tools.verifyCodeSignature(of: stagedProgram)
            } catch {
                throw EmbeddedOllamaInstallError.signatureInvalid
            }
            try Task.checkCancellation()

            let finalDirectory = paths.versionDirectory(release.version)
            try? fileManager.removeItem(at: finalDirectory)
            try fileManager.moveItem(at: stagingDirectory, to: finalDirectory)
        } catch {
            try? fileManager.removeItem(at: stagingDirectory)
            throw error
        }

        // Switch to the new version, then clear out older ones.
        try release.version.write(to: paths.currentVersionFile, atomically: true, encoding: .utf8)
        removeVersions(except: release.version)
        report(.progress(1))
        report(.message(appString("Ollama \(release.version) installed")))
    }

    private func removeVersions(except keptVersion: String) {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(atPath: paths.versionsDirectory.path) else { return }
        for entry in entries where entry != keptVersion {
            try? fileManager.removeItem(at: paths.versionsDirectory.appendingPathComponent(entry))
        }
    }
}

/// Turns a stream of 0...1 fractions into occasional whole percentages.
/// A reference type because the download callback may fire from any thread.
private nonisolated final class ProgressStepTracker: @unchecked Sendable {
    private let stepSize: Double
    private let lock = NSLock()
    private var nextThreshold: Double

    init(stepSize: Double) {
        self.stepSize = stepSize
        self.nextThreshold = stepSize
    }

    /// The percentage (0–100) the first time `fraction` reaches each step, otherwise `nil`.
    func percentIfCrossedNextStep(_ fraction: Double) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        guard fraction >= nextThreshold else { return nil }
        nextThreshold = (fraction / stepSize).rounded(.down) * stepSize + stepSize
        return Int((fraction * 100).rounded(.down))
    }
}
