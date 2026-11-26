import Foundation
import Testing
import UniformTypeIdentifiers
@testable import SakuraAgent

struct AttachedDocumentTextReaderTests {
    private func writeTemporaryFile(named name: String, contents: Data) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try contents.write(to: url)
        return url
    }

    @Test func readsMarkdownAndPlainText() throws {
        let markdown = try writeTemporaryFile(named: "notes.md", contents: Data("# Title\nbody".utf8))
        let plain = try writeTemporaryFile(named: "notes.txt", contents: Data("hello".utf8))
        #expect(AttachedDocumentTextReader().readText(from: markdown) == "# Title\nbody")
        #expect(AttachedDocumentTextReader().readText(from: plain) == "hello")
    }

    @Test func readsCodeAndMathSources() throws {
        let latex = try writeTemporaryFile(named: "proof.tex", contents: Data("\\int_0^1 x\\,dx".utf8))
        let swift = try writeTemporaryFile(named: "a.swift", contents: Data("let x = 1".utf8))
        #expect(AttachedDocumentTextReader().readText(from: latex) == "\\int_0^1 x\\,dx")
        #expect(AttachedDocumentTextReader().readText(from: swift) == "let x = 1")
    }

    @Test func readsRichTextDocuments() throws {
        let rtf = "{\\rtf1\\ansi Hello rich}"
        let url = try writeTemporaryFile(named: "doc.rtf", contents: Data(rtf.utf8))
        #expect(AttachedDocumentTextReader().readText(from: url)?.contains("Hello rich") == true)
    }

    @Test func decodesShiftJIS() throws {
        let data = try #require("日本語".data(using: .shiftJIS))
        let url = try writeTemporaryFile(named: "jp.txt", contents: data)
        #expect(AttachedDocumentTextReader().readText(from: url) == "日本語")
    }

    @Test func truncatesToMaximum() throws {
        let url = try writeTemporaryFile(named: "long.txt", contents: Data(String(repeating: "a", count: 50).utf8))
        #expect(AttachedDocumentTextReader(maxCharacters: 10).readText(from: url)?.count == 10)
    }

    @Test func rejectsEmptyAndUnreadablePages() throws {
        let empty = try writeTemporaryFile(named: "empty.txt", contents: Data())
        let pages = try writeTemporaryFile(named: "broken.pages", contents: Data("not a zip".utf8))
        #expect(AttachedDocumentTextReader().readText(from: empty) == nil)
        #expect(AttachedDocumentTextReader().readText(from: pages) == nil)
    }

    @Test func pickerOffersImagesDocumentsAndCode() {
        let types = AttachedDocumentTextReader.pickerContentTypes
        #expect(types.contains(.image))
        #expect(types.contains(.pdf))
        #expect(types.contains(.sourceCode))
        #expect(types.contains { $0.preferredFilenameExtension == "pages" || $0.tags[.filenameExtension]?.contains("pages") == true })
    }
}
