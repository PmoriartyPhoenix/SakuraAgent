import Foundation

/// Every on-disk location the app's private, child-process SearXNG instance
/// uses — all under Application Support, same inline-helper pattern as
/// `DictionaryUpdateCoordinator.defaultCacheDirectory`. Nothing here is
/// shared with any other SearXNG instance the user might run themselves;
/// this app no longer talks to one (see `SearxngTransport`).
nonisolated struct SearxngPaths: Sendable {
    let root: URL

    init(root: URL = SearxngPaths.defaultRoot) {
        self.root = root
    }

    static var defaultRoot: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SakuraAgent/SearXNG", isDirectory: true)
    }

    /// The extracted SearXNG source tree (`pip install -e` target).
    var sourceDirectory: URL { root.appendingPathComponent("src", isDirectory: true) }
    /// Records which pinned commit `sourceDirectory` was extracted from, so
    /// `SearxngInstallationChecker` can tell a stale install from a current
    /// one without re-downloading anything.
    var sourceVersionFile: URL { sourceDirectory.appendingPathComponent(".sakura-version") }

    var venvDirectory: URL { root.appendingPathComponent("venv", isDirectory: true) }
    var venvPythonURL: URL { venvDirectory.appendingPathComponent("bin/python3") }
    var venvPipURL: URL { venvDirectory.appendingPathComponent("bin/pip") }

    var settingsFile: URL { root.appendingPathComponent("settings.yml") }

    /// Owner-only (`0700`) directory for the Unix socket — see
    /// `SearxngServiceController`. Kept separate from `root` so it can be
    /// wiped and recreated on every launch without touching the install.
    var runDirectory: URL { root.appendingPathComponent("run", isDirectory: true) }
    var socketURL: URL { runDirectory.appendingPathComponent("searxng.sock") }
}
