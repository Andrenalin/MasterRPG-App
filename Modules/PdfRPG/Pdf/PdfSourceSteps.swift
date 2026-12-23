// @copyright André Trettin

#if !os(tvOS)

import Foundation
import GeneratorRPG
import PDFKit
import os.log

/// The steps the PDF sources share: the tables of the whole PDF and the portraits of its stat blocks. A reader that fails
/// leaves the import without that part, not without the rest; the failure is logged.
extension PdfRootModel {
    /// The document of the PDF item `itemId` for a reader, downloaded when it is only an iCloud placeholder.
    /// - Throws: `PdfSourceError` when the file cannot be opened or needs a password.
    func readableDocument(for itemId: UUID) async throws -> sending PDFDocument {
        guard let document = await itemController.pdfDocument(for: itemId) else { throw PdfSourceError.unavailable }
        guard !document.isLocked else { throw PdfSourceError.locked }
        return document
    }

    /// The table reader reads every page, like "New Table from PDF" does, so an import of the whole book gets the same
    /// Tables: the text reader's labels only tell it which text is a map key or a stat block (no table).
    func documentTables(
        name: String, document: sending PDFDocument, text: AdventureText, progress: AdventurePdfProgressHandler?
    ) async throws -> PdfTableContent {
        let pages = Set(1...max(1, document.pageCount))
        do {
            let found = try await TablePdfImport.readAll(document, pageNumbers: pages, adventureText: text) { reading in
                progress?(AdventurePdfProgress(step: .readingTables, completed: reading.completed, total: reading.total, page: reading.page))
            }
            return PdfTableContent(name: name, tables: found.dice, lists: found.lists)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Logger(subsystem: "PdfRPG", category: "Import").notice("The tables of a PDF could not be read: \(error.localizedDescription, privacy: .private)")
            return PdfTableContent(name: name, tables: [])
        }
    }

    /// The pictures that belong to a stat block, named after the PDF: the other pictures are not read.
    func portraitPictures(
        name: String, document: sending PDFDocument, text: AdventureText, classification: AdventureClassification,
        progress: AdventurePdfProgressHandler?
    ) async throws -> [AdventurePicture] {
        guard classification.segments.contains(where: { $0.kind == .character }) else { return [] }
        let found = try await AdventurePdfPictures.read(
            document, text: text, classification: classification,
            including: { if case .character = $0 { true } else { false } },
            progress: progress
        )
        // A picture the model sees as a map is no portrait.
        let pictures = try await AdventurePdfPictures.refined(found, text: text, classification: classification, progress: progress)
        return await PdfAdventureAssembly.named(pictures, pdfName: name)
    }
}

#endif
