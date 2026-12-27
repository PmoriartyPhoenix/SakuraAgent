import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Gets a picture or PDF ready for the reader: formats it reads are passed on as they are; other pictures
/// (such as a photo from an iPhone in HEIC) are converted to PNG in the work folder. The original is never changed.
nonisolated enum ScanInputPreparer {
    enum PrepareError: Error, Equatable {
        case unsupported(String)
        case unreadablePicture
    }

    static func prepare(_ input: URL, workFolder: URL) throws -> URL {
        let ext = input.pathExtension.lowercased()
        if AudiverisBridge.supportedInputExtensions.contains(ext) { return input }
        guard let type = UTType(filenameExtension: ext), type.conforms(to: .image) else { throw PrepareError.unsupported(ext) }
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw PrepareError.unreadablePicture
        }
        try FileManager.default.createDirectory(at: workFolder, withIntermediateDirectories: true)
        let output = workFolder.appendingPathComponent(input.deletingPathExtension().lastPathComponent + ".png")
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw PrepareError.unreadablePicture
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw PrepareError.unreadablePicture }
        return output
    }
}
