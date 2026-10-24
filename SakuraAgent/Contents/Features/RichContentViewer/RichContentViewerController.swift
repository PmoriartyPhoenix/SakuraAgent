import Foundation
import Observation

/// Side channel from `ImageSearchToolSource` (and any future rich-content
/// tool) to the "search-media" window — mirrors `SearchActivityStatusReporter`'s
/// shape (ManifoldKit's chat transcript has no hook for this), but for
/// opening a whole separate window rather than updating inline status text.
@MainActor
@Observable
final class RichContentViewerController {
    private(set) var currentItem: RichContentItem?

    func present(_ payload: RichContentPayload) {
        currentItem = RichContentItem(payload: payload)
    }
}
