// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import RPGResourcesDebug
import Testing

@testable import GeneratorRPG

/// Page 16 of "FantasyERPS" is a filled-in sample character sheet: its boxes hold one Character's values.
@Suite("Table PDF sample character sheet")
struct TablePdfSampleSheetTests {
    @Test("A rule book's filled-in sample sheet gives no lists")
    func sampleSheetGivesNoLists() async throws {
        let url = try #require(ResourcesDebug.testPdfUrls.first { $0.lastPathComponent == "FantasyERPS.pdf" })
        let document = try #require(PDFDocument(url: url))

        let found = try await TablePdfImport.readAll(document, pages: 16...16, readsImageText: false)

        #expect(found.lists.isEmpty, "\(found.lists.map(\.name))")
    }
}

#endif
