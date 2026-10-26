import Foundation

/// The real AppKit/Accessibility-facing half of the page-pointer overlay,
/// kept behind a protocol so `WebPointerOverlayController`'s activation,
/// permission-gating, and navigation-confirmation logic is unit-testable
/// with a fake — same "untested real OS client behind a tested logic
/// layer" split as `SpeechRecognitionEngine`/`VoiceInputCoordinator`.
@MainActor
protocol SafariOverlayDriving: AnyObject {
    /// Shows (or updates, if already showing) the overlay with these
    /// targets positioned over Safari's frontmost window.
    func show(targets: [PagePointerTarget])
    func hide()
    /// The host of whatever page Safari's frontmost window currently
    /// shows, or `nil` if Safari isn't running or has no window — used to
    /// decide whether a navigation request needs user confirmation.
    func currentSafariHost() -> String?
    /// Opens `url` in Safari specifically, not the system default browser.
    func openInSafari(_ url: URL)
}
