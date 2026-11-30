import Testing
@testable import SakuraAgent

@MainActor
struct AttachedDocumentStoreTests {
    @Test func startsEmptyAndReportsNothingAttached() {
        let store = AttachedDocumentStore()
        #expect(store.isEmpty)
        #expect(store.lookup(name: nil) == .nothingAttached)
    }

    @Test func attachingTheSameFileAgainReplacesTheOlderCopy() {
        let store = AttachedDocumentStore()
        store.add(fileName: "Notes.txt", text: "old")
        store.add(fileName: "notes.TXT", text: "new")

        #expect(store.documents.count == 1)
        #expect(store.documents.first?.text == "new")
    }

    @Test func aBlankNameMeansTheOnlyDocument() {
        let store = AttachedDocumentStore()
        store.add(fileName: "a.txt", text: "alpha")

        #expect(store.lookup(name: nil) == .found(AttachedDocument(fileName: "a.txt", text: "alpha")))
        #expect(store.lookup(name: "   ") == .found(AttachedDocument(fileName: "a.txt", text: "alpha")))
    }

    @Test func aBlankNameWithSeveralDocumentsIsAmbiguous() {
        let store = AttachedDocumentStore()
        store.add(fileName: "a.txt", text: "alpha")
        store.add(fileName: "b.txt", text: "beta")

        #expect(store.lookup(name: nil) == .ambiguous(availableNames: ["a.txt", "b.txt"]))
    }

    @Test func exactNameMatchIgnoresCase() {
        let store = AttachedDocumentStore()
        store.add(fileName: "Report.pdf", text: "r")
        store.add(fileName: "Report.pdf.bak", text: "b")

        #expect(store.lookup(name: "report.PDF") == .found(AttachedDocument(fileName: "Report.pdf", text: "r")))
    }

    @Test func aPartialNameFindsTheOneDocumentContainingIt() {
        let store = AttachedDocumentStore()
        store.add(fileName: "Budget 2026.xlsx", text: "b")
        store.add(fileName: "Notes.txt", text: "n")

        #expect(store.lookup(name: "budget") == .found(AttachedDocument(fileName: "Budget 2026.xlsx", text: "b")))
    }

    @Test func aPartialNameMatchingSeveralDocumentsIsAmbiguous() {
        let store = AttachedDocumentStore()
        store.add(fileName: "report-a.txt", text: "a")
        store.add(fileName: "report-b.txt", text: "b")
        store.add(fileName: "other.txt", text: "o")

        #expect(store.lookup(name: "report") == .ambiguous(availableNames: ["report-a.txt", "report-b.txt"]))
    }

    @Test func anUnknownNameListsWhatIsAttached() {
        let store = AttachedDocumentStore()
        store.add(fileName: "a.txt", text: "alpha")

        #expect(store.lookup(name: "missing") == .notFound(availableNames: ["a.txt"]))
    }

    @Test func clearRemovesEverything() {
        let store = AttachedDocumentStore()
        store.add(fileName: "a.txt", text: "alpha")
        store.clear()

        #expect(store.isEmpty)
    }

    @Test func removeDropsOnlyThatDocumentIgnoringCase() {
        let store = AttachedDocumentStore()
        store.add(fileName: "a.txt", text: "alpha")
        store.add(fileName: "b.txt", text: "beta")

        store.remove(fileName: "A.TXT")

        #expect(store.documents.map(\.fileName) == ["b.txt"])
    }
}
