import Foundation
import ManifoldKit

/// Exposes two tools to the model for Website Helper / General Helper's
/// page-pointer overlay: `open_safari_page` (navigate, subject to
/// `WebPointerOverlayController`'s same-host-only-auto-navigate rule) and
/// `point_at_page_elements` (arrow + label overlay). Neither tool ever
/// activates the overlay itself — `point_at_page_elements` simply reports
/// back that it's off if the user hasn't turned it on — so this tool
/// source can never be what triggers an Accessibility permission request;
/// only the user's own activation button does that.
///
/// Kept as thin JSON-argument parsing delegating straight to
/// `WebPointerOverlayController` (which carries the actual logic and is
/// what's unit-tested), the same shape as `ImageSearchToolSource` — and,
/// like that type, left without a test file of its own: `ChatSession` has
/// no lightweight standalone constructor to drive `resolve(...)` with in a
/// unit test.
@MainActor
final class PagePointerToolSource: SessionToolSource {
    private let controller: WebPointerOverlayController

    init(controller: WebPointerOverlayController) {
        self.controller = controller
    }

    nonisolated func toolDefinitions(for session: ChatSession) async -> [ToolDefinition] {
        [
            ToolDefinition(
                name: "open_safari_page",
                description: """
                Open or navigate to a URL in Safari as part of guiding the user through a task on a web \
                page. Navigating to a page on the same site the user is already looking at happens \
                immediately; any other URL waits for the user to explicitly accept it in a popup — do \
                not claim you've navigated there until the user confirms it.
                """,
                parameters: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "url": .object(["type": .string("string"), "description": .string("The https URL to open")]),
                        "reason": .object(["type": .string("string"), "description": .string("Brief reason, shown to the user if confirmation is needed")])
                    ]),
                    "required": .array([.string("url"), .string("reason")])
                ])
            ),
            ToolDefinition(
                name: "point_at_page_elements",
                description: """
                Show arrow(s) pointing at specific elements on the currently open Safari page, each \
                with a short label, to help the user find something (e.g. a button or field). Only \
                works once the user has turned on the page-pointer overlay themselves; if it isn't on, \
                this tool tells you so instead of showing anything — ask the user to turn it on rather \
                than retrying silently.
                """,
                parameters: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "targets": .object([
                            "type": .string("array"),
                            "items": .object([
                                "type": .string("object"),
                                "properties": .object([
                                    "element_description": .object([
                                        "type": .string("string"),
                                        "description": .string("What the element looks like or is labeled, e.g. \"the Publish button\"")
                                    ]),
                                    "label": .object(["type": .string("string"), "description": .string("Short text to show next to the arrow")])
                                ]),
                                "required": .array([.string("element_description"), .string("label")])
                            ])
                        ])
                    ]),
                    "required": .array([.string("targets")])
                ])
            )
        ]
    }

    nonisolated func resolve(toolName: String, arguments: String, session: ChatSession) async throws -> ToolResult {
        switch toolName {
        case "open_safari_page":
            return await resolveOpenSafariPage(arguments: arguments)
        case "point_at_page_elements":
            return await resolvePointAtPageElements(arguments: arguments)
        default:
            return ToolResult(callId: toolName, content: "Unknown tool: \(toolName)", errorKind: .unknownTool)
        }
    }

    private func resolveOpenSafariPage(arguments: String) async -> ToolResult {
        guard
            let data = arguments.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let urlString = json["url"] as? String,
            let url = URL(string: urlString),
            url.scheme?.lowercased() == "https"
        else {
            return ToolResult(callId: "open_safari_page", content: "Invalid arguments: url must be a valid https URL", errorKind: .invalidArguments)
        }
        let reason = (json["reason"] as? String) ?? ""
        let navigatedImmediately = await controller.requestNavigation(to: url, reason: reason)
        let wasBlockedBySafeBrowsing = await MainActor.run { controller.blockedNavigationWarning != nil }
        let content: String
        if wasBlockedBySafeBrowsing {
            content = "Couldn't open \(url.absoluteString) — Google Safe Browsing flagged it as unsafe. Don't suggest this page again."
        } else if navigatedImmediately {
            content = "Opened \(url.absoluteString) in Safari."
        } else {
            content = "Waiting for the user to confirm opening \(url.absoluteString) in a popup — do not say you've navigated there yet."
        }
        return ToolResult(callId: "open_safari_page", content: content)
    }

    private func resolvePointAtPageElements(arguments: String) async -> ToolResult {
        guard await MainActor.run(body: { controller.isActive }) else {
            return ToolResult(
                callId: "point_at_page_elements",
                content: "The page-pointer overlay isn't turned on. Ask the user to turn it on (the "
                    + "pointer button next to the mode picker) before using this tool."
            )
        }
        guard
            let data = arguments.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let rawTargets = json["targets"] as? [[String: Any]],
            !rawTargets.isEmpty
        else {
            return ToolResult(callId: "point_at_page_elements", content: "Invalid arguments", errorKind: .invalidArguments)
        }
        let targets = rawTargets.compactMap { raw -> PagePointerTarget? in
            guard
                let elementDescription = raw["element_description"] as? String, !elementDescription.isEmpty,
                let label = raw["label"] as? String, !label.isEmpty
            else { return nil }
            return PagePointerTarget(elementDescription: elementDescription, label: label)
        }
        guard !targets.isEmpty else {
            return ToolResult(callId: "point_at_page_elements", content: "Invalid arguments", errorKind: .invalidArguments)
        }
        await MainActor.run {
            controller.setTargets(targets)
        }
        return ToolResult(callId: "point_at_page_elements", content: "Pointing at \(targets.count) element(s) on the page for the user.")
    }
}
