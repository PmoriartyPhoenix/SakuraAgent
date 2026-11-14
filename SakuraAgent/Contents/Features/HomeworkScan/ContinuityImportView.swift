import SwiftUI
import AppKit

/// An invisible AppKit view that receives pictures from Continuity Camera
/// ("Import from iPhone": Take Photo or Scan Documents). The system adds the
/// device submenu to any menu item carrying `importFromDeviceIdentifier`,
/// and delivers the result to a responder that advertises it can accept an
/// image return type — no camera permission involved.
final class ContinuityImportNSView: NSView, NSServicesMenuRequestor {
    var onImagePicked: ((Data) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Any? {
        if let returnType, NSImage.imageTypes.contains(returnType.rawValue) { return self }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    func readSelection(from pasteboard: NSPasteboard) -> Bool {
        guard
            let image = NSImage(pasteboard: pasteboard),
            let tiffData = image.tiffRepresentation,
            let bitmap = NSBitmapImageRep(data: tiffData),
            let pngData = bitmap.representation(using: .png, properties: [:])
        else { return false }
        onImagePicked?(pngData)
        return true
    }

    /// Pops up a one-item menu whose item AppKit expands into the nearby
    /// iPhone/iPad choices.
    func showImportMenu() {
        window?.makeFirstResponder(self)
        let menu = NSMenu()
        let importItem = NSMenuItem(title: String(localized: "Import from iPhone or iPad"), action: nil, keyEquivalent: "")
        importItem.identifier = NSMenuItem.importFromDeviceIdentifier
        menu.addItem(importItem)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height), in: self)
    }
}

/// Lets a SwiftUI button reach the AppKit view above.
@MainActor
final class ContinuityImportHandle {
    weak var view: ContinuityImportNSView?
    func showImportMenu() { view?.showImportMenu() }
}

struct ContinuityImportAnchor: NSViewRepresentable {
    let handle: ContinuityImportHandle
    let onImagePicked: (Data) -> Void

    func makeNSView(context: Context) -> ContinuityImportNSView {
        let view = ContinuityImportNSView()
        view.onImagePicked = onImagePicked
        handle.view = view
        return view
    }

    func updateNSView(_ view: ContinuityImportNSView, context: Context) {
        view.onImagePicked = onImagePicked
        handle.view = view
    }
}
