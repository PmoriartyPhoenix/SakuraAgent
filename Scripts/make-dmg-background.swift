// Draws the DMG window background (an arrow between the app and Applications
// icon positions). Usage: swift make-dmg-background.swift <output.png>
import AppKit

let width = 600, height = 400
guard CommandLine.arguments.count > 1 else {
    FileHandle.standardError.write(Data("usage: make-dmg-background.swift <output.png>\n".utf8))
    exit(1)
}

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
) else { exit(1) }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

NSColor.white.setFill()
NSRect(x: 0, y: 0, width: width, height: height).fill()

// Arrow centered between the icons (y is flipped: AppKit origin is bottom-left).
let y: CGFloat = 400 - 190
let arrow = NSBezierPath()
arrow.lineWidth = 8
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
arrow.move(to: NSPoint(x: 235, y: y))
arrow.line(to: NSPoint(x: 360, y: y))
arrow.move(to: NSPoint(x: 335, y: y + 25))
arrow.line(to: NSPoint(x: 365, y: y))
arrow.line(to: NSPoint(x: 335, y: y - 25))
NSColor(calibratedWhite: 0.55, alpha: 1).setStroke()
arrow.stroke()

let text = "Drag SakuraAgent to Applications to install" as NSString
let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 14),
    .foregroundColor: NSColor(calibratedWhite: 0.4, alpha: 1),
]
let size = text.size(withAttributes: attrs)
text.draw(at: NSPoint(x: (CGFloat(width) - size.width) / 2, y: 50), withAttributes: attrs)

NSGraphicsContext.restoreGraphicsState()
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
