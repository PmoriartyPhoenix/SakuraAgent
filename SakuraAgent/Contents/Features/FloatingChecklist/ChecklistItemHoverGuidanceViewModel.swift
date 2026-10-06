import Foundation
import Observation

/// Drives the hover (rollover) guidance card's reveal/dismiss state for one
/// checklist (plan: "hovering over a section header or an item (after a
/// short delay of about 0.4s to avoid flicker) opens a card"). The delay
/// itself is driven by the view with an async sleep, which then calls
/// `completeHoverIfStillPending`; keeping the delay out of this type is
/// what makes "hover delay, cancel, pin, dismiss" (the plan's own test
/// item) testable without waiting on a real timer — same approach as
/// Phase 3's `BilingualTitleFadeViewModel`.
///
/// Also the accessibility seam (plan: "hover is not available to everyone,
/// so provide click-to-pin, keyboard focus, and VoiceOver equivalents"):
/// `pin(itemID:)` is meant to be called from a tap, a keyboard activation,
/// or a VoiceOver accessibility action — all of which reveal the same card
/// without needing hover at all, and keep it open until `dismiss()`.
@MainActor
@Observable
final class ChecklistItemHoverGuidanceViewModel {
    private(set) var revealedItemID: String?
    private(set) var isPinned = false

    private var pendingHoverItemID: String?

    /// Call when the pointer enters an item. Does nothing while a card is
    /// pinned — a pin always wins over hover until explicitly dismissed.
    func beginHover(itemID: String) {
        guard !isPinned else { return }
        pendingHoverItemID = itemID
    }

    /// Call after the reveal delay elapses. Only reveals if the pointer is
    /// still over the same item that started the delay — if hover moved
    /// away or ended in the meantime, this is a no-op.
    func completeHoverIfStillPending(itemID: String) {
        guard !isPinned, pendingHoverItemID == itemID else { return }
        revealedItemID = itemID
    }

    /// Call when the pointer leaves an item, cancelling any pending reveal
    /// and dismissing the card if it was showing for this item.
    func endHover(itemID: String) {
        guard !isPinned else { return }
        if pendingHoverItemID == itemID {
            pendingHoverItemID = nil
        }
        if revealedItemID == itemID {
            revealedItemID = nil
        }
    }

    /// Reveals the card for `itemID` and keeps it open regardless of hover.
    func pin(itemID: String) {
        pendingHoverItemID = nil
        revealedItemID = itemID
        isPinned = true
    }

    func dismiss() {
        pendingHoverItemID = nil
        revealedItemID = nil
        isPinned = false
    }
}
