import AppKit
import ApplicationServices

/// The real `SafariOverlayDriving` — finds Safari's frontmost window and
/// reads its address bar via the Accessibility API, and opens URLs
/// specifically in Safari (not the system default browser).
///
/// Deliberately scoped to Accessibility only, never Apple Events/
/// Automation: reading Safari's current URL is done through its toolbar's
/// address `AXTextField` rather than AppleScript, so activating the
/// overlay only ever needs the one Accessibility permission the
/// activation prompt asks for — never a second, separate Automation
/// permission prompt the user wasn't told about.
///
/// Left untested, like `SFSpeechRecognitionEngine`'s real OS calls and
/// `FloatingChecklistPanelController`'s AppKit glue: this sandbox has no
/// live Safari window or granted Accessibility permission to exercise it
/// against. See `Docs/Decisions/Phase13-Safari-Page-Pointer-Overlay.md` —
/// verify against a real Mac with Safari open before relying on this.
@MainActor
final class SafariAccessibilityOverlayDriver: SafariOverlayDriving {
    private static let safariBundleIdentifier = "com.apple.Safari"

    private let windowController = SafariPointerOverlayWindowController()

    func show(targets: [PagePointerTarget]) {
        guard let window = Self.frontmostSafariWindow() else {
            windowController.hide()
            return
        }
        let locatedTargets = targets.map { target in
            (target, Self.locateCocoaPoint(describedBy: target.elementDescription, in: window))
        }
        windowController.update(frame: Self.cocoaScreenFrame(of: window), targets: locatedTargets)
        windowController.show()
    }

    func hide() {
        windowController.hide()
    }

    func currentSafariHost() -> String? {
        guard
            let window = Self.frontmostSafariWindow(),
            let addressField = Self.addressField(in: window),
            let urlString = Self.stringValue(of: addressField)
        else { return nil }
        let normalized = urlString.contains("://") ? urlString : "https://\(urlString)"
        return URL(string: normalized)?.host
    }

    func openInSafari(_ url: URL) {
        guard let safariURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.safariBundleIdentifier) else {
            NSWorkspace.shared.open(url)
            return
        }
        NSWorkspace.shared.open([url], withApplicationAt: safariURL, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Accessibility tree

    private static func frontmostSafariApplication() -> AXUIElement? {
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == safariBundleIdentifier }) else {
            return nil
        }
        return AXUIElementCreateApplication(app.processIdentifier)
    }

    private static func frontmostSafariWindow() -> AXUIElement? {
        guard let app = frontmostSafariApplication() else { return nil }
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success, let value else {
            return nil
        }
        return (value as! AXUIElement) // swiftlint:disable:this force_cast
    }

    /// Safari's toolbar address field is exposed as an `AXTextField` whose
    /// value is the current page's URL. Bounded breadth-first search since
    /// the toolbar sits a few levels into the window's child tree, not
    /// directly on it.
    private static func addressField(in window: AXUIElement) -> AXUIElement? {
        search(window, maxDepth: 6, maxVisited: 400) { element in
            role(of: element) == (kAXTextFieldRole as String)
        }
    }

    private static func locateCocoaPoint(describedBy description: String, in window: AXUIElement) -> CGPoint? {
        let needleWords = Set(description.lowercased().split(separator: " ").map(String.init))
        guard !needleWords.isEmpty else { return nil }
        let match = search(window, maxDepth: 40, maxVisited: 4000) { element in
            let haystack = [title(of: element), descriptionAttribute(of: element), stringValue(of: element)]
                .compactMap { $0 }
                .joined(separator: " ")
                .lowercased()
            guard !haystack.isEmpty else { return false }
            return needleWords.contains { haystack.contains($0) }
        }
        guard let match, let axPosition = point(of: match, attribute: kAXPositionAttribute), let axSize = size(of: match) else {
            return nil
        }
        let cocoaOrigin = cocoaPoint(fromAXPoint: axPosition, elementHeight: axSize.height)
        return CGPoint(x: cocoaOrigin.x + axSize.width / 2, y: cocoaOrigin.y + axSize.height / 2)
    }

    /// Breadth-first so a shallow, more-specific match is preferred over
    /// one buried deep in the tree, in the rare case several elements
    /// happen to mention the same word.
    private static func search(_ root: AXUIElement, maxDepth: Int, maxVisited: Int, matches: (AXUIElement) -> Bool) -> AXUIElement? {
        var queue: [(AXUIElement, Int)] = [(root, 0)]
        var visited = 0
        while !queue.isEmpty, visited < maxVisited {
            let (element, depth) = queue.removeFirst()
            visited += 1
            if matches(element) { return element }
            guard depth < maxDepth else { continue }
            for child in children(of: element) {
                queue.append((child, depth + 1))
            }
        }
        return nil
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else {
            return []
        }
        return (value as? [AXUIElement]) ?? []
    }

    private static func role(of element: AXUIElement) -> String? { stringAttribute(element, kAXRoleAttribute) }
    private static func title(of element: AXUIElement) -> String? { stringAttribute(element, kAXTitleAttribute) }
    private static func descriptionAttribute(of element: AXUIElement) -> String? { stringAttribute(element, kAXDescriptionAttribute) }
    private static func stringValue(of element: AXUIElement) -> String? { stringAttribute(element, kAXValueAttribute) }

    private static func stringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func point(of element: AXUIElement, attribute: String) -> CGPoint? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success, let axValue = value else {
            return nil
        }
        var point = CGPoint.zero
        guard AXValueGetValue((axValue as! AXValue), .cgPoint, &point) else { return nil } // swiftlint:disable:this force_cast
        return point
    }

    private static func size(of element: AXUIElement) -> CGSize? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &value) == .success, let axValue = value else {
            return nil
        }
        var size = CGSize.zero
        guard AXValueGetValue((axValue as! AXValue), .cgSize, &size) else { return nil } // swiftlint:disable:this force_cast
        return size
    }

    private static func cocoaScreenFrame(of window: AXUIElement) -> CGRect? {
        guard let axPosition = point(of: window, attribute: kAXPositionAttribute), let axSize = size(of: window) else {
            return nil
        }
        let origin = cocoaPoint(fromAXPoint: axPosition, elementHeight: axSize.height)
        return CGRect(origin: origin, size: axSize)
    }

    /// The Accessibility API reports positions top-left-origin, relative
    /// to the whole display space; AppKit's own screen coordinates are
    /// bottom-left-origin, relative to the primary screen. This assumes a
    /// single main screen — a documented limitation, not verified against
    /// multi-monitor setups in this sandbox (no live display to test
    /// against; see the Phase 13 decisions doc).
    private static func cocoaPoint(fromAXPoint axPoint: CGPoint, elementHeight: CGFloat) -> CGPoint {
        let mainScreenHeight = NSScreen.screens.first?.frame.height ?? (axPoint.y + elementHeight)
        return CGPoint(x: axPoint.x, y: mainScreenHeight - axPoint.y - elementHeight)
    }
}
