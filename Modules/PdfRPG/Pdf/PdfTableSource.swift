// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG

/// What the PDF module hands over for "New Table from PDF": the name of the PDF and the dice tables found in it.
public struct PdfTableContent: Sendable {
    public init(name: String, tables: [PdfExtractedTable]) {
        self.name = name
        self.tables = tables
    }

    public let name: String
    public let tables: [PdfExtractedTable]
}

public extension PdfRootModel {
    /// The dice tables of the PDF item `itemId`. Downloads the file when it is only an iCloud placeholder. They
    /// are read off the main actor; `progress` tells where the reading is, page by page.
    func tableContent(for itemId: UUID, progress: TablePdfProgressHandler? = nil) async throws -> PdfTableContent {
        guard let document = await itemController.pdfDocument(for: itemId) else {
            throw PdfSourceError.unavailable
        }
        let name = itemController.nameSync(itemId: itemId)
        return PdfTableContent(name: name, tables: try await TablePdfImport.read(document, progress: progress))
    }
}

#endif
