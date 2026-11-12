import Foundation
import Security

/// Writes `settings.yml` for the app's private SearXNG instance on every
/// launch — cheap to regenerate, and guarantees the instance can never drift
/// from what this app expects: JSON output enabled (SearXNG ships with it
/// off and returns 403 for `format=json` otherwise — a likely cause of
/// silently-failing searches before this instance was app-managed), no
/// public listener, and the rate limiter off since the only possible caller
/// is this app itself.
nonisolated struct SearxngSettingsWriter: Sendable {
    private let paths: SearxngPaths
    private let randomSecretKey: @Sendable () -> String

    init(paths: SearxngPaths, randomSecretKey: @escaping @Sendable () -> String = SearxngSettingsWriter.generateSecretKey) {
        self.paths = paths
        self.randomSecretKey = randomSecretKey
    }

    func write() throws {
        let yaml = """
        use_default_settings: true

        general:
          debug: false

        server:
          secret_key: "\(randomSecretKey())"
          limiter: false
          public_instance: false
          image_proxy: false

        search:
          formats:
            - html
            - json
        """
        try FileManager.default.createDirectory(at: paths.root, withIntermediateDirectories: true)
        try yaml.write(to: paths.settingsFile, atomically: true, encoding: .utf8)
    }

    /// A fresh 32-byte hex secret per launch — nothing persists across
    /// restarts that would need a stable key (no cookies/sessions this app
    /// relies on), so there's no reason to store and reuse one.
    static func generateSecretKey() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}
