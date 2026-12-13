import AppKit

/// Remembers, across one quit-and-reopen, that the next launch should pick up
/// the chat the user was in instead of starting a new conversation.
nonisolated struct RelaunchChatResumeFlag {
    private static let key = "SakuraAgent.ReopenLastChatOnNextLaunch"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func mark() {
        defaults.set(true, forKey: Self.key)
    }

    /// `true` once after `mark()`: reading it clears it, so only the one relaunch resumes the chat.
    func consume() -> Bool {
        let isMarked = defaults.bool(forKey: Self.key)
        defaults.removeObject(forKey: Self.key)
        return isMarked
    }
}

/// Quits the app and opens it again, used when a setting (the language) only
/// takes full effect on a fresh launch.
enum AppRelauncher {
    /// Closes every window, quits, and opens the app again once this process is
    /// gone. The next launch resumes the last chat (see `RelaunchChatResumeFlag`).
    @MainActor
    static func relaunch() {
        RelaunchChatResumeFlag().mark()

        // A helper outlives this process: it waits for this process to exit (so two
        // copies never run their servers together) and then opens the app again.
        // `$0` is the app's path and `$1` this process's ID, passed as arguments so
        // neither is parsed as shell text.
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = [
            "-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open -n \"$0\"",
            Bundle.main.bundlePath, String(ProcessInfo.processInfo.processIdentifier)
        ]
        try? helper.run()

        // Close the Settings sheet and every window so none is left on screen.
        for window in NSApplication.shared.windows {
            if let parent = window.sheetParent {
                parent.endSheet(window)
            }
            window.close()
        }
        NSApplication.shared.terminate(nil)

        // If quitting was held up, stop the servers the same way a normal quit does and exit anyway.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            (NSApplication.shared.delegate as? AppDelegate)?.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
            exit(0)
        }
    }
}
