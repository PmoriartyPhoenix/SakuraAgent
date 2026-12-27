import SwiftUI

/// One or more music-font (Bravura) glyphs drawn side by side to fit a small box, for the gallery's buttons. The font is
/// read from the app bundle by `MusicFontGlyphs`, so no installation is needed.
struct MusicGlyphIcon: View {
    let codepoints: [UInt32]

    var body: some View {
        Canvas { context, size in
            // Lay the glyphs out in staff spaces (y up), then fit them into the box.
            var combined = Path()
            var cursor: CGFloat = 0
            for codepoint in codepoints {
                guard let cgPath = MusicFontGlyphs.shared.path(for: codepoint) else { continue }
                let bounds = cgPath.boundingBoxOfPath
                let moved = Path(cgPath).applying(CGAffineTransform(translationX: cursor - bounds.minX, y: 0))
                combined.addPath(moved)
                cursor += bounds.width + 0.4
            }
            let box = combined.boundingRect
            guard box.width > 0, box.height > 0 else { return }
            let scale = min(size.width / box.width, size.height / box.height)
            // Flip (the font's y points up), scale, and centre.
            var transform = CGAffineTransform(translationX: -box.minX, y: -box.maxY)
            transform = transform.concatenating(CGAffineTransform(scaleX: scale, y: -scale))
            transform = transform.concatenating(CGAffineTransform(translationX: (size.width - box.width * scale) / 2, y: (size.height - box.height * scale) / 2))
            context.fill(combined.applying(transform), with: .foreground)
        }
        .accessibilityHidden(true)
    }
}
