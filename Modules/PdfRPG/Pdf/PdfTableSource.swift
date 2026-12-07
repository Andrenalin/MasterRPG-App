// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG

/// What the PDF module hands over for "New Table from PDF": the name of the PDF, the dice tables and the lists found in it.
public struct PdfTableContent: Sendable {
    public init(name: String, tables: [PdfExtractedTable], lists: [PdfExtractedList] = []) {
        self.name = name
        self.tables = tables
        self.lists = lists
    }

    public let name: String
    public let tables: [PdfExtractedTable]
    public let lists: [PdfExtractedList]

    /// Nothing was found.
    public var isEmpty: Bool { tables.isEmpty && lists.isEmpty }
    /// Dice tables and lists.
    public var count: Int { tables.count + lists.count }
}

public extension PdfRootModel {
    /// The dice tables and the lists of the PDF item `itemId`. Downloads the file when it is only an iCloud placeholder. They
    /// are read off the main actor; `progress` tells where the reading is, page by page.
    func tableContent(for itemId: UUID, progress: TablePdfProgressHandler? = nil) async throws -> PdfTableContent {
        guard let document = await itemController.pdfDocument(for: itemId) else {
            throw PdfSourceError.unavailable
        }
        let name = itemController.nameSync(itemId: itemId)
        let found = try await TablePdfImport.readAll(document, progress: progress)
        return PdfTableContent(name: name, tables: found.dice, lists: found.lists)
    }
}

#endif
