// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import PdfRPG

// MARK: - §5 Bugs

@MainActor
@Suite("Code audit 30 – PdfRPG bugs")
struct CodeAudit30PdfTests {
    private func section(page: Int?) -> PdfSection {
        PdfSection(heading: "Classes", summary: "Character classes.", pageNumber: page)
    }

    @Test("A page the model made up is not stored as a bookmark page (§5.35)", arguments: [0, -3, 11, 999])
    func pageOutsideTheDocumentIsDropped(page: Int) {
        let entry = PdfBookmarkMerge.entry(for: section(page: page), pageLabel: { _ in nil }, pageCount: 10)
        #expect(entry.pageLabel.isEmpty, "got \(entry.pageLabel)")
        #expect(PdfBookmarkMerge.newEntries(for: [section(page: page)], existing: [], pageLabel: { _ in nil }, pageCount: 10).first?.pageLabel.isEmpty ?? true)
    }

    @Test("A page inside the document keeps its label (§5.35)")
    func pageInsideTheDocumentIsKept() {
        let entry = PdfBookmarkMerge.entry(for: section(page: 3), pageLabel: { "iii-\($0)" }, pageCount: 10)
        #expect(entry.pageLabel == "iii-3")
        #expect(PdfPageNumber.pageIndex(for: 3, pageCount: 10) == 2)
        #expect(PdfPageNumber.pageIndex(for: 0, pageCount: 10) == nil)
        #expect(PdfPageNumber.pageIndex(for: 11, pageCount: 10) == nil)
    }
}

#endif
