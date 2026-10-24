import AppKit
import CoreGraphics
import SwiftUI

/// The trackpad-as-finger-drawer canvas: captures raw indirect touches the
/// same way system Trackpad Handwriting does — moving a finger over the
/// trackpad surface draws, with no click required — and forwards every
/// stroke to `EquationInputCoordinator`. Falls back to ordinary click-and-
/// drag for a mouse, or for anyone who prefers clicking.
///
/// Coordinates handed to the coordinator are canvas-local, origin top-left,
/// y increasing downward — the same convention `MathSymbolTemplates` and
/// `EquationLayoutParser` assume throughout this feature.
struct TrackpadDrawingView: NSViewRepresentable {
    let coordinator: EquationInputCoordinator

    func makeNSView(context: Context) -> DrawingSurfaceView {
        let view = DrawingSurfaceView()
        view.coordinator = coordinator
        return view
    }

    func updateNSView(_ nsView: DrawingSurfaceView, context: Context) {
        nsView.coordinator = coordinator
        // `coordinator` is `@Observable`; reading its properties in
        // `draw(_:)` below (a plain AppKit method, not a tracked SwiftUI
        // body) doesn't register with Observation. `EquationPadWindowView`'s
        // body does read the coordinator elsewhere, though, so a mutation
        // there triggers this `updateNSView` call on every re-render — good
        // enough to keep the ink in sync without hand-rolled tracking.
        nsView.needsDisplay = true
    }

    final class DrawingSurfaceView: NSView {
        var coordinator: EquationInputCoordinator?
        private var isPointerLocked = false

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            allowedTouchTypes = [.indirect]
            wantsRestingTouches = true
            // Guards against a previous run leaving the global cursor
            // association disconnected if the app quit mid-stroke.
            CGAssociateMouseAndMouseCursorPosition(1)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("TrackpadDrawingView.DrawingSurfaceView does not support NSCoder")
        }

        deinit {
            if isPointerLocked {
                CGAssociateMouseAndMouseCursorPosition(1)
                NSCursor.unhide()
            }
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil { unlockPointer() }
        }

        // MARK: - Touch (finger, no click needed)

        override func touchesBegan(with event: NSEvent) {
            guard let touch = event.touches(matching: .began, in: self).first else { return }
            window?.makeFirstResponder(self)
            lockPointer()
            coordinator?.beginStroke(at: canvasPoint(for: touch))
            needsDisplay = true
        }

        override func touchesMoved(with event: NSEvent) {
            guard let touch = event.touches(matching: .moved, in: self).first else { return }
            coordinator?.extendCurrentStroke(to: canvasPoint(for: touch))
            needsDisplay = true
        }

        override func touchesEnded(with event: NSEvent) {
            guard event.touches(matching: .ended, in: self).first != nil else { return }
            unlockPointer()
            coordinator?.endStroke()
            needsDisplay = true
        }

        override func touchesCancelled(with event: NSEvent) {
            unlockPointer()
            coordinator?.endStroke()
            needsDisplay = true
        }

        private func canvasPoint(for touch: NSTouch) -> CGPoint {
            // `normalizedPosition` is relative to the physical trackpad
            // surface, not this view: (0,0) is its lower-left corner and
            // (1,1) its upper-right, regardless of `isFlipped`. Flipping `y`
            // here is what makes "up" on the trackpad move the pen up on
            // this y-down canvas.
            let normalized = touch.normalizedPosition
            return CGPoint(x: normalized.x * bounds.width, y: (1 - normalized.y) * bounds.height)
        }

        // MARK: - Mouse fallback

        override func mouseDown(with event: NSEvent) {
            coordinator?.beginStroke(at: convert(event.locationInWindow, from: nil))
        }

        override func mouseDragged(with event: NSEvent) {
            coordinator?.extendCurrentStroke(to: convert(event.locationInWindow, from: nil))
            needsDisplay = true
        }

        override func mouseUp(with event: NSEvent) {
            coordinator?.endStroke()
            needsDisplay = true
        }

        // MARK: - Pointer lock

        /// While a finger is actively drawing, the system pointer has no
        /// reason to move — letting it wander (or letting the trackpad's own
        /// cursor-acceleration jitter show through) is a distraction on top
        /// of a canvas that's reading raw finger position directly.
        private func lockPointer() {
            guard !isPointerLocked else { return }
            isPointerLocked = true
            CGAssociateMouseAndMouseCursorPosition(0)
            NSCursor.hide()
        }

        func unlockPointer() {
            guard isPointerLocked else { return }
            isPointerLocked = false
            CGAssociateMouseAndMouseCursorPosition(1)
            NSCursor.unhide()
        }

        // MARK: - Drawing

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            NSColor.textBackgroundColor.setFill()
            bounds.fill()
            guard let coordinator else { return }
            NSColor.labelColor.setStroke()
            for stroke in coordinator.allInkStrokes where stroke.count > 1 {
                let path = NSBezierPath()
                path.lineWidth = 3
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.move(to: stroke[0])
                for point in stroke.dropFirst() {
                    path.line(to: point)
                }
                path.stroke()
            }
        }
    }
}
