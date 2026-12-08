// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import PDFKit

/// What the PDF module hands over for "New Adventure from PDF": the name of the PDF and its text
/// as titles and content, with the report on how far the text can be trusted, and its pictures.
public struct PdfAdventureContent: Sendable {
    /// Without `creatures` the stat blocks of `text` are read here, with their portraits among `pictures`.
    public init(
        name: String, text: AdventureText, pictures: [AdventurePicture] = [], tables: PdfTableContent? = nil, maps: PdfMapContent? = nil,
        creatures: PdfCreatureContent? = nil
    ) {
        self.name = name
        self.text = text
        self.pictures = pictures
        self.tables = tables ?? PdfTableContent(name: name, tables: [])
        self.maps = maps ?? PdfMapContent(name: name, maps: [])
        self.creatures = creatures ?? PdfCreatureContent(name: name, text: text, classification: text.classified(), pictures: pictures)
    }

    public let name: String
    public let text: AdventureText
    /// The pictures of the PDF, named after the PDF, in reading order. Each says which section it
    /// sits in and whether it belongs to the story, to a creature or to a map.
    public let pictures: [AdventurePicture]
    /// The dice tables and lists on the pages whose text is labelled as a table. The table reader read them from where the
    /// words stand; the text of the section stays as it is.
    public let tables: PdfTableContent
    /// The levels whose text is a map key and that have a picture, made by the same reader as "New Map from PDF" (their
    /// pictures are also in `pictures`, as `AdventureMap.pictureIndex` says).
    public let maps: PdfMapContent
    /// The creatures and persons of the stat blocks, made by the same reader as "New Monsters & NPCs from PDF" (their
    /// portraits are also in `pictures`, as `PdfCreatureContent.portraitIndices` says).
    public let creatures: PdfCreatureContent
}

public extension PdfRootModel {
    /// The text and the pictures of the PDF item `itemId`. Downloads the file when it is only an
    /// iCloud placeholder. Both are read off the main actor; `progress` tells where the reading is,
    /// page by page.
    func adventureContent(for itemId: UUID, progress: AdventurePdfProgressHandler? = nil) async throws -> PdfAdventureContent {
        guard let document = await itemController.pdfDocument(for: itemId) else {
            throw PdfSourceError.unavailable
        }
        let name = itemController.nameSync(itemId: itemId)
        let text = try await AdventurePdfText.read(document, progress: progress)
        let classification = text.classified()
        let pictures = try await AdventurePdfPictures.read(document, text: text, classification: classification, progress: progress)
        let tables = try await tableContent(name: name, document: document, text: text, classification: classification, progress: progress)
        let named = AdventurePdfPictures.named(pictures, pdfName: name)
        let maps = PdfMapContent(name: name, maps: AdventureMapReader.maps(in: text, classification: classification, pictures: named))
        let creatures = PdfCreatureContent(name: name, text: text, classification: classification, pictures: named)
        return PdfAdventureContent(name: name, text: text, pictures: named, tables: tables, maps: maps, creatures: creatures)
    }

    /// The sections the text reader labelled as tables go to the table reader: it reads the dice tables and lists on their
    /// pages. A reader that fails leaves the Adventure without tables, not without text.
    private func tableContent(
        name: String, document: sending PDFDocument, text: AdventureText, classification: AdventureClassification, progress: AdventurePdfProgressHandler?
    ) async throws -> PdfTableContent {
        let pages = classification.pages(of: .table, in: text)
        guard !pages.isEmpty else { return PdfTableContent(name: name, tables: []) }
        do {
            let found = try await TablePdfImport.readAll(document, pageNumbers: pages, adventureText: text) { reading in
                progress?(AdventurePdfProgress(step: .readingTables, completed: reading.completed, total: reading.total))
            }
            return PdfTableContent(name: name, tables: found.dice, lists: found.lists)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return PdfTableContent(name: name, tables: [])
        }
    }
}

#endif
