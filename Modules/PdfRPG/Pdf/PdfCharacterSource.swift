// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import PDFKit

/// What the PDF module hands over for "New Character from PDF": the sheet's text and its picture.
public struct PdfSourceContent: Sendable {
    public init(name: String, pages: [CharacterPdfPage], pairs: [CharacterSheetPair] = [], portraitImageData: Data?) {
        self.name = name
        self.pages = pages
        self.pairs = pairs
        self.portraitImageData = portraitImageData
    }

    public let name: String
    /// The cleaned text of the first pages, with their page numbers.
    public let pages: [CharacterPdfPage]
    /// The label and value pairs read from the sheet by position (`CharacterSheetGeometryReader`):
    /// the filled form fields, the printed text or what OCR recognizes.
    public let pairs: [CharacterSheetPair]
    /// The largest image of the first pages (JPEG or JPEG 2000 bytes), usually the portrait.
    public let portraitImageData: Data?
}

public enum PdfSourceError: LocalizedError {
    case unavailable

    public var errorDescription: String? {
        String(localized: "The PDF could not be opened.", bundle: .module)
    }
}

public extension PdfRootModel {
    /// The text and the portrait of the PDF item `itemId`. Downloads the file when it is only an
    /// iCloud placeholder. The text is read and the image searched off the main actor.
    ///
    /// - Parameter knownLabels: names a reference Character has; the reader also knows them as labels.
    func sourceContent(for itemId: UUID, knownLabels: [String] = []) async throws -> PdfSourceContent {
        guard let document = await itemController.pdfDocument(for: itemId) else {
            throw PdfSourceError.unavailable
        }
        let name = itemController.nameSync(itemId: itemId)
        let pages = try await CharacterPdfPageReader.pages(of: document)
        let pairs = try await Self.sheetPairs(in: document, knownLabels: knownLabels)
        let portrait = await Self.portraitImageData(in: document)
        return PdfSourceContent(name: name, pages: pages, pairs: pairs, portraitImageData: portrait)
    }

    /// Reads the pieces of text and form fields with their places and pairs them. `PDFDocument` is
    /// not `Sendable`; this only reads it, as the portrait search does.
    @concurrent
    private static func sheetPairs(in document: PDFDocument, knownLabels: [String]) async throws -> [CharacterSheetPair] {
        try await CharacterSheetGeometryReader.pairs(of: document, knownLabels: knownLabels).pairs
    }

    /// `PDFDocument` is not `Sendable`; the search only reads it, and nothing changes the
    /// document while the import runs.
    @concurrent
    private static func portraitImageData(in document: PDFDocument) async -> Data? {
        PdfEmbeddedImageExtractor.largestImageData(in: document)
    }
}

#endif
