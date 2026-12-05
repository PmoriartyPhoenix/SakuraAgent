import Foundation
import UniformTypeIdentifiers

/// What kind of thing the user picked to attach: an image (staged on the draft for the
/// vision-capable models) or a document (read to text). The paperclip and the toolbar's
/// attach button both route their pick through this, so they behave identically.
nonisolated enum PickedAttachment: Equatable {
    case image(mimeType: String)
    case document

    /// Decides by the file's content type, falling back to its extension; anything that is not
    /// a recognizable image is treated as a document.
    static func classify(_ url: URL) -> PickedAttachment {
        let contentType = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
            ?? UTType(filenameExtension: url.pathExtension)
        if let contentType, contentType.conforms(to: .image), let mimeType = contentType.preferredMIMEType {
            return .image(mimeType: mimeType)
        }
        return .document
    }
}
