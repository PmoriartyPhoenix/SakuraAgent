import SwiftUI

/// Draws one arrow + callout label per target, in the overlay panel's own
/// panel-relative coordinate space. `nil` points (an element the locator
/// couldn't find) are skipped rather than guessed at — pointing at the
/// wrong thing is worse than not pointing at all.
struct PagePointerOverlayView: View {
    /// Points are in AppKit/Cocoa (bottom-left-origin) coordinates, same
    /// space `SafariPointerOverlayWindowController` positions the panel
    /// in; this view flips to SwiftUI's own top-left-origin space itself.
    let targets: [(PagePointerTarget, CGPoint?)]

    var body: some View {
        GeometryReader { geometry in
            ForEach(targets, id: \.0.id) { target, point in
                if let point {
                    pointerMarker(label: target.label, at: CGPoint(x: point.x, y: geometry.size.height - point.y))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func pointerMarker(label: String, at point: CGPoint) -> some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.callout.bold())
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.yellow, in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(.black)
            Image(systemName: "arrowshape.down.fill")
                .font(.title)
                .foregroundStyle(.yellow)
                .shadow(radius: 2)
        }
        .position(x: point.x, y: point.y - 40)
    }
}
