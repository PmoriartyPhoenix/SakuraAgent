import Testing
import Foundation
@testable import SakuraAgent

struct SearxngSettingsWriterTests {
    private func makeTempPaths() -> SearxngPaths {
        SearxngPaths(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true))
    }

    @Test func writesJSONFormatAndPrivacySettings() throws {
        let paths = makeTempPaths()
        let writer = SearxngSettingsWriter(paths: paths, randomSecretKey: { "deadbeef" })

        try writer.write()

        let contents = try String(contentsOf: paths.settingsFile, encoding: .utf8)
        #expect(contents.contains("- json"))
        #expect(contents.contains("limiter: false"))
        #expect(contents.contains("public_instance: false"))
        #expect(contents.contains("secret_key: \"deadbeef\""))
    }

    @Test func twoWritersWithTheDefaultGeneratorProduceDifferentSecrets() throws {
        let paths = makeTempPaths()
        try SearxngSettingsWriter(paths: paths).write()
        let first = try String(contentsOf: paths.settingsFile, encoding: .utf8)

        try SearxngSettingsWriter(paths: paths).write()
        let second = try String(contentsOf: paths.settingsFile, encoding: .utf8)

        #expect(first != second)
    }
}
