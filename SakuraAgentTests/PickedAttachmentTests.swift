import Testing
import Foundation
@testable import SakuraAgent

struct PickedAttachmentTests {
    private func makeFile(named name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try Data("x".utf8).write(to: url)
        return url
    }

    @Test func imagesAreClassifiedWithTheirMimeType() throws {
        #expect(PickedAttachment.classify(try makeFile(named: "photo.png")) == .image(mimeType: "image/png"))
        #expect(PickedAttachment.classify(try makeFile(named: "photo.jpg")) == .image(mimeType: "image/jpeg"))
    }

    @Test func textPdfAndOfficeFilesAreDocuments() throws {
        for name in ["notes.txt", "plan.md", "paper.pdf", "report.docx", "essay.pages", "main.swift"] {
            #expect(PickedAttachment.classify(try makeFile(named: name)) == .document, "\(name)")
        }
    }

    @Test func aFileWithNoKnownTypeIsADocument() throws {
        #expect(PickedAttachment.classify(try makeFile(named: "mystery.zzzunknown")) == .document)
    }

    @Test func aMissingFileIsClassifiedByItsExtension() {
        let missing = URL(fileURLWithPath: "/tmp/does-not-exist-\(UUID().uuidString).png")
        #expect(PickedAttachment.classify(missing) == .image(mimeType: "image/png"))
    }
}
