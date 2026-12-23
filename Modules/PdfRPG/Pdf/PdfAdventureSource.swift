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
        creatures: PdfCreatureContent? = nil, classification: AdventureClassification? = nil
    ) {
        let classification = classification ?? text.classified()
        self.name = name
        self.text = text
        self.classification = classification
        self.pictures = pictures
        self.tables = tables ?? PdfTableContent(name: name, tables: [])
        self.maps = maps ?? PdfMapContent(name: name, maps: [])
        self.creatures = creatures ?? PdfCreatureContent(name: name, text: text, classification: classification, pictures: pictures)
    }

    public let name: String
    public let text: AdventureText
    /// What the text reader labelled the paragraphs of `text` as (`text.classified()`), kept so the save does not work it out again.
    public let classification: AdventureClassification
    /// The pictures of the PDF, named after the PDF, in reading order. Each says which section it
    /// sits in and whether it belongs to the story, to a creature or to a map.
    public let pictures: [AdventurePicture]
    /// The dice tables and lists of the whole PDF, the same as "New Table from PDF" finds. The table reader read them from
    /// where the words stand; the Adventure leaves the paragraphs the text reader labelled as table out and links the Table.
    public var tables: PdfTableContent
    /// The levels whose text is a map key and that have a picture, made by the same reader as "New Map from PDF" (their
    /// pictures are also in `pictures`, as `AdventureMap.pictureIndex` says).
    public var maps: PdfMapContent
    /// The creatures and persons of the stat blocks, made by the same reader as "New Monsters & NPCs from PDF" (their
    /// portraits are also in `pictures`, as `PdfCreatureContent.portraitIndices` says).
    public var creatures: PdfCreatureContent
    /// The language the PDF is written in: the items of the import get their name, description and tags in it.
    public var language = OutputLanguage.forCurrentLocale()
    /// What the library has already is used instead of being made again (see `PdfImportSettings`).
    public var reusesExisting = false
    /// The reference Character the user chose as the template of the stat blocks (their Characters are read into its structure);
    /// `nil` reads them as they are.
    public var templateId: UUID?

    /// The content without the kinds of item that are not wanted. What would have become one stays in the Adventure: the
    /// text of a stat block, a map key or a table as text, their pictures as Photos.
    public func making(maps makesMaps: Bool, characters makesCharacters: Bool, tables makesTables: Bool) -> PdfAdventureContent {
        var content = self
        if !makesMaps { content.maps = PdfMapContent(name: maps.name, maps: []) }
        if !makesCharacters { content.creatures = PdfCreatureContent(name: creatures.name, creatures: []) }
        if !makesTables { content.tables = PdfTableContent(name: tables.name, tables: []) }
        return content
    }
}

/// The steps that follow the reading of the text and the pictures of a PDF: labelling the paragraphs, naming the pictures,
/// reading the maps and the stat blocks. They are CPU-bound work on values; `PdfRootModel` is main-actor, and a plain
/// `async` function would run there too, so each one leaves the caller's actor.
enum PdfAdventureAssembly {
    @concurrent
    static func classification(of text: AdventureText) async -> AdventureClassification {
        text.classified()
    }

    @concurrent
    static func named(_ pictures: [AdventurePicture], pdfName: String) async -> [AdventurePicture] {
        AdventurePdfPictures.named(pictures, pdfName: pdfName)
    }

    @concurrent
    static func maps(
        name: String, text: AdventureText, classification: AdventureClassification, pictures: [AdventurePicture]
    ) async -> PdfMapContent {
        PdfMapContent(name: name, maps: AdventureMapReader.maps(in: text, classification: classification, pictures: pictures))
    }

    @concurrent
    static func creatures(
        name: String, text: AdventureText, classification: AdventureClassification, pictures: [AdventurePicture]
    ) async -> PdfCreatureContent {
        PdfCreatureContent(name: name, text: text, classification: classification, pictures: pictures)
    }
}

public extension PdfRootModel {
    /// Page `number` (1-based) of the PDF item `itemId` as a picture, `nil` when the file or the page is not available. The
    /// review of an Adventure made from the PDF shows it.
    func pageSnapshot(of itemId: UUID, pageNumber number: Int, longSide: CGFloat = PdfPageSnapshot.reviewLongSide) async -> PdfPageSnapshot? {
        guard let document = await itemController.pdfDocument(for: itemId) else { return nil }
        return await PdfPageImage.snapshot(of: document, pageNumber: number, longSide: longSide)
    }

    /// A renderer for the pages of the PDF item `itemId` that keeps the file open, `nil` when the file is not available. The
    /// screen of "New Adventure from PDF" shows the pages with it while they are read.
    func pageSnapshotter(of itemId: UUID) async -> PdfPageSnapshotter? {
        guard let document = await itemController.pdfDocument(for: itemId) else { return nil }
        return PdfPageSnapshotter(document: document)
    }

    /// The name of the PDF item `itemId`.
    func pdfName(of itemId: UUID) -> String {
        itemController.nameSync(itemId: itemId)
    }

    /// The text and the pictures of the PDF item `itemId`. Downloads the file when it is only an
    /// iCloud placeholder. Everything that reads the document or works on what was read runs off the main actor (the readers
    /// and `PdfAdventureAssembly`); `progress` tells where the reading is, page by page. `language` is the language the items
    /// are described in; when it is `nil` the language of the PDF is detected.
    /// - Parameter readsTables: `false` when no Tables are made: the book is not searched for them.
    func adventureContent(
        for itemId: UUID, language chosen: OutputLanguage? = nil, readsTables: Bool = true,
        progress: AdventurePdfProgressHandler? = nil
    ) async throws -> PdfAdventureContent {
        let document = try await readableDocument(for: itemId)
        let name = itemController.nameSync(itemId: itemId)
        let text = try await AdventurePdfText.read(document, progress: progress)
        let language = if let chosen { chosen } else { await PdfDocumentLanguage.detect(in: text) }
        let classification = await PdfAdventureAssembly.classification(of: text)
        // The import refuses a PDF without text or with garbled text: its pictures and tables are not read for nothing.
        if text.sections.isEmpty || !text.report.blockingIssues.isDisjoint(with: [.noTextLayer, .garbledEncoding]) {
            return PdfAdventureContent(name: name, text: text, classification: classification)
        }
        let found = try await AdventurePdfPictures.read(document, text: text, classification: classification, progress: progress)
        // The on-device model says what each picture shows: a map the text does not know, no map for a drawing of a tower.
        let pictures = try await AdventurePdfPictures.refined(found, text: text, classification: classification, progress: progress)
        let tables = readsTables
            ? try await documentTables(name: name, document: document, text: text, progress: progress)
            : PdfTableContent(name: name, tables: [])
        let named = await PdfAdventureAssembly.named(pictures, pdfName: name)
        let maps = await PdfAdventureAssembly.maps(name: name, text: text, classification: classification, pictures: named)
        let creatures = await PdfAdventureAssembly.creatures(name: name, text: text, classification: classification, pictures: named)
        var content = PdfAdventureContent(
            name: name, text: text, pictures: named, tables: tables, maps: maps, creatures: creatures, classification: classification
        )
        content.language = language
        return content
    }
}

#endif
