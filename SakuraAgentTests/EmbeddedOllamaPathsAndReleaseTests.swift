import Testing
import Foundation
@testable import SakuraAgent

struct EmbeddedOllamaPathsAndReleaseTests {
    private func makePaths(userID: UInt32 = 501) -> (EmbeddedOllamaPaths, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ollama-paths-\(UUID().uuidString)", isDirectory: true)
        return (EmbeddedOllamaPaths(root: root, userID: userID, chosenPort: nil, sharedModelsDirectory: root.appendingPathComponent("shared"), legacyUserModelsDirectory: root.appendingPathComponent("legacy")), root)
    }

    @Test func eachUserGetsTheirOwnLoopbackPort() {
        let (first, _) = makePaths(userID: 501)
        let (second, _) = makePaths(userID: 502)
        #expect(first.port == 40_501)
        #expect(first.port != second.port)
        #expect(first.serverURL == URL(string: "http://127.0.0.1:40501")!)
        #expect(first.hostAddress == "127.0.0.1:40501")
    }

    @Test func modelsAlwaysUseTheSharedFolder() {
        let (paths, root) = makePaths()
        #expect(paths.modelsDirectory == root.appendingPathComponent("shared"))
        #expect(EmbeddedOllamaPaths.defaultSharedModelsDirectory.path.hasPrefix("/Users/Shared/"))
    }

    @Test func nothingIsInstalledUntilTheVersionFileAndProgramExist() throws {
        let (paths, root) = makePaths()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(paths.installedVersion == nil)

        try FileManager.default.createDirectory(at: paths.versionDirectory("1.2.3"), withIntermediateDirectories: true)
        try "1.2.3".write(to: paths.currentVersionFile, atomically: true, encoding: .utf8)
        #expect(paths.installedVersion == nil) // program missing

        FileManager.default.createFile(atPath: paths.binaryURL(version: "1.2.3").path, contents: Data("x".utf8), attributes: [.posixPermissions: 0o755])
        #expect(paths.installedVersion == "1.2.3")
        #expect(paths.installedBinaryURL == paths.binaryURL(version: "1.2.3"))
    }

    @Test func versionsCompareNumerically() {
        #expect(OllamaVersionComparison.isNewer("0.10.0", than: "0.9.0"))
        #expect(OllamaVersionComparison.isNewer("v0.40.22", than: "0.40.21"))
        #expect(OllamaVersionComparison.isNewer("1.0", than: "0.99.9"))
        #expect(!OllamaVersionComparison.isNewer("0.40.22", than: "0.40.22"))
        #expect(!OllamaVersionComparison.isNewer("0.40.22-rc1", than: "0.40.22"))
        #expect(!OllamaVersionComparison.isNewer("0.9.0", than: "0.10.0"))
    }

    private func releaseJSON(digest: String?, assetName: String = "ollama-darwin.tgz") -> Data {
        let digestPart = digest.map { ",\"digest\":\"\($0)\"" } ?? ""
        return Data("""
        {"tag_name":"v0.41.0","assets":[{"name":"\(assetName)","browser_download_url":"https://example.com/ollama-darwin.tgz"\(digestPart)}]}
        """.utf8)
    }

    @Test func parsesTheLatestReleaseWithItsChecksum() {
        let hash = String(repeating: "ab", count: 32)
        let release = GitHubEmbeddedOllamaReleaseFetcher.parseRelease(from: releaseJSON(digest: "sha256:\(hash.uppercased())"))
        #expect(release == EmbeddedOllamaRelease(version: "0.41.0", downloadURL: URL(string: "https://example.com/ollama-darwin.tgz")!, sha256: hash))
    }

    @Test func refusesReleasesWithoutAUsableChecksum() {
        #expect(GitHubEmbeddedOllamaReleaseFetcher.parseRelease(from: releaseJSON(digest: nil)) == nil)
        #expect(GitHubEmbeddedOllamaReleaseFetcher.parseRelease(from: releaseJSON(digest: "sha256:short")) == nil)
        #expect(GitHubEmbeddedOllamaReleaseFetcher.parseRelease(from: releaseJSON(digest: "md5:" + String(repeating: "a", count: 64))) == nil)
        #expect(GitHubEmbeddedOllamaReleaseFetcher.parseRelease(from: releaseJSON(digest: "sha256:" + String(repeating: "a", count: 64), assetName: "other.zip")) == nil)
        #expect(GitHubEmbeddedOllamaReleaseFetcher.parseRelease(from: Data("nope".utf8)) == nil)
    }

    @Test func thePinnedFallbackHasAFullChecksum() {
        #expect(EmbeddedOllamaRelease.pinned.sha256.count == 64)
        #expect(EmbeddedOllamaRelease.pinned.downloadURL.absoluteString.contains(EmbeddedOllamaRelease.pinned.version))
    }
}
