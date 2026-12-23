// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import PDFKit

/// What the PDF module hands over for "New Character from PDF": the sheet's pairs and its picture.
public struct PdfSourceContent: Sendable {
    public init(name: String, pairs: [CharacterSheetPair], portraitImageData: Data?) {
        self.name = name
        self.pairs = pairs
        self.portraitImageData = portraitImageData
    }

    public let name: String
    /// The label and value pairs read from the sheet by position (`CharacterSheetGeometryReader`):
    /// the filled form fields, the printed text or what OCR recognizes.
    public let pairs: [CharacterSheetPair]
    /// The largest image of the first pages (JPEG or JPEG 2000 bytes), usually the portrait.
    public let portraitImageData: Data?
    /// The language the PDF is written in: the Character's name, description and tags are generated in it.
    public var language = OutputLanguage.forCurrentLocale()
}

public enum PdfSourceError: LocalizedError {
    case unavailable
    /// The file needs a password: its pages have no text and render blank until it is entered.
    case locked

    public var errorDescription: String? {
        switch self {
        case .unavailable: String(localized: "The PDF could not be opened.", bundle: .module)
        case .locked: String(localized: "The PDF is protected by a password and cannot be read.", bundle: .module)
        }
    }
}

public extension PdfRootModel {
    /// The text and the portrait of the PDF item `itemId`. Downloads the file when it is only an
    /// iCloud placeholder. The text is read and the image searched off the main actor.
    ///
    /// - Parameter knownLabels: names a reference Character has; the reader also knows them as labels.
    func sourceContent(for itemId: UUID, knownLabels: [String] = []) async throws -> PdfSourceContent {
        let document = try await readableDocument(for: itemId)
        let name = itemController.nameSync(itemId: itemId)
        let language = await documentLanguage(for: itemId)
        let pairs = try await Self.sheetPairs(in: document, knownLabels: knownLabels)
        let portrait = await Self.portraitImageData(in: document)
        var content = PdfSourceContent(name: name, pairs: pairs, portraitImageData: portrait)
        content.language = language
        return content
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
        let data = PdfEmbeddedImageExtractor.largestImageData(in: document)
        // A search that a cancel cut short has found a part of the pictures only: no portrait is better than a wrong one.
        return Task.isCancelled ? nil : data
    }
}

#endif
