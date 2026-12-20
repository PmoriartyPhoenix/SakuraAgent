import Foundation

/// The environment given to programs this app starts (node, python, brew, ...).
///
/// When the app runs as an Xcode preview host it carries `DYLD_INSERT_LIBRARIES`
/// pointing at a preview-only library. A child program inherits that, cannot
/// find the library next to its own executable, and the system aborts it and
/// shows a "node quit unexpectedly" or "Python quit unexpectedly" crash notice.
/// Dropping every `DYLD_*` variable avoids those false crash reports and is
/// harmless for ordinary runs, where the app has none.
nonisolated enum ChildProcessEnvironment {
    /// `base` without the dynamic-loader variables (`DYLD_*`, `__XPC_DYLD_*`).
    static func scrubbed(_ base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        base.filter { !$0.key.hasPrefix("DYLD_") && !$0.key.hasPrefix("__XPC_DYLD_") }
    }

    /// `true` while Xcode is running this app only to draw a SwiftUI preview.
    static var isRunningForXcodePreviews: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }
}
