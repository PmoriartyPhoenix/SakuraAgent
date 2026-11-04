import Foundation
import AppKit

/// Opens a web page only if it passes a per-mode link policy, rather than
/// ever opening a model-proposed URL silently (plan: "the app shows an
/// 'Open this page' button rather than opening silently").
///
/// One reusable type covers both modes' policies from the plan:
/// - Website Helper: `allowedHostSuffixes: ["wix.com"]` — only `wix.com`
///   and its subdomains.
/// - General Helper: `allowedHostSuffixes: nil` — any host is fine as long
///   as it's https; the app still only opens on click, with the full
///   domain shown (a UI concern, not this type's).
nonisolated struct AllowedWebPageOpener {
    private let allowedHostSuffixes: [String]?
    private let openURL: @Sendable (URL) -> Void

    init(
        allowedHostSuffixes: [String]? = ["wix.com"],
        openURL: @escaping @Sendable (URL) -> Void = { url in NSWorkspace.shared.open(url) }
    ) {
        self.allowedHostSuffixes = allowedHostSuffixes
        self.openURL = openURL
    }

    /// https only, always; host must equal or be a subdomain of one of
    /// `allowedHostSuffixes` when that list is non-`nil`. The suffix check
    /// requires a leading dot (`.wix.com`) rather than a bare substring
    /// match, so a look-alike domain like `wix.com.evil.example` or
    /// `evilwix.com` is rejected.
    func isAllowed(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), !host.isEmpty else {
            return false
        }
        guard let allowedHostSuffixes else { return true }
        return allowedHostSuffixes.contains { suffix in
            host == suffix || host.hasSuffix(".\(suffix)")
        }
    }

    /// Returns whether the page was actually opened.
    @discardableResult
    func open(_ url: URL) -> Bool {
        guard isAllowed(url) else { return false }
        openURL(url)
        return true
    }

    /// Same allowlist gate as `open(_:)`, plus a Google Safe Browsing
    /// check (see `SafeBrowsingChecker`) run in between: a URL that fails
    /// the allowlist is rejected exactly as before, without ever
    /// touching the network; one that passes it is only actually opened
    /// if Safe Browsing finds no threat, or couldn't be checked at all
    /// (no API key configured, or the lookup failed) — fails open on
    /// "couldn't check," closed only on an explicit threat match.
    func openIfSafe(_ url: URL, safeBrowsingChecker: SafeBrowsingChecker = SafeBrowsingChecker()) async -> WebPageOpenResult {
        guard isAllowed(url) else { return .blockedByAllowlist }
        if case .unsafe(let threatTypes) = await safeBrowsingChecker.check(url) {
            return .blockedBySafeBrowsing(threatTypes: threatTypes)
        }
        openURL(url)
        return .opened
    }
}

nonisolated enum WebPageOpenResult: Equatable, Sendable {
    case opened
    case blockedByAllowlist
    case blockedBySafeBrowsing(threatTypes: [String])
}
