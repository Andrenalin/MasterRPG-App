// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import PdfRPG

@MainActor
@Suite("Code audit 31: PdfRPG bugs")
struct CodeAudit31PdfBugTests {
    /// §5.37: the single "Extract Information" adds only new, non-blank bookmarks, like the batch.
    @Test("Applying the same extraction twice adds its sections once")
    func repeatedExtractionAddsSectionsOnce() {
        let root = PdfRootModel.testRoot()
        let itemId = UUID()
        root.itemController.replace(model: PdfModel(id: itemId, name: "Rules", entries: []), isInsert: true)
        let content = PdfSummaryAnalysis(
            title: "Rules",
            summary: "",
            tags: [],
            sections: [
                PdfSection(heading: "Chapter One", summary: "A beginning", pageNumber: 3),
                PdfSection(heading: "   ", summary: "Blank heading", pageNumber: 4),
            ]
        )
        let selection = PdfPropertySelection(applyTitle: false, applyDescription: false, applyTags: false)

        root.editController.applyExtractedContent(content, to: itemId, selection: selection, forceSave: false)
        root.editController.applyExtractedContent(content, to: itemId, selection: selection, forceSave: false)

        #expect(root.itemController.itemOrEmpty(for: itemId).entries.map(\.name) == ["Chapter One"])
    }
}

/// CODE_AUDIT_31 §5.53: the viewer kept the previous document's search.
@MainActor
@Suite("Code audit 31: PDF viewer search")
struct CodeAudit31PdfSearchTests {
    @Test("Another document starts with an empty search")
    func switchingDocumentClearsSearch() {
        let model = PdfSearchModel()
        model.pdfId = UUID()
        model.displaySearchText = "dragon"
        model.search(for: "dragon")
        model.currentIndex = 3

        model.switchDocument(to: UUID())

        #expect(model.searchText.isEmpty)
        #expect(model.displaySearchText.isEmpty)
        #expect(model.currentIndex == 0)
    }
}
