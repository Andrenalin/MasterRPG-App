// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import Foundation
import GeneratorRPG
import MapRPG
import PdfRPG
import PhotoRPG
import TableRPG

extension AdventureRootModel {
    /// The real modules behind "New Adventure from PDF": the PDF module's text and this module's save.
    @MainActor
    var pdfImportSteps: AdventurePdfImportSteps {
        AdventurePdfImportSteps(
            read: { [pdfRoot] pdfId, language, progress in
                try await pdfRoot.adventureContent(
                    for: pdfId, language: language, readsTables: PdfImportSelection.adventureTables.isOn, progress: progress
                )
            },
            language: { [pdfRoot] pdfId in await pdfRoot.documentLanguage(for: pdfId) },
            save: { [weak self] content, reporter in
                guard let self else { return AdventurePdfImportResult(adventureId: UUID()) }
                return await importAdventure(content, progress: reporter.tell, made: reporter.made)
            },
            name: { [weak self] id in self?.itemController.itemSync(for: id)?.name ?? "" },
            title: { [pdfRoot] pdfId in pdfRoot.pdfName(of: pdfId) },
            templateName: { [weak self] id in self?.characterRoot.templateName(for: id) ?? "" },
            pages: { [pdfRoot] pdfId in await pdfRoot.pageSnapshotter(of: pdfId) },
            review: { [weak self] session, pages in self?.makePdfReview(session, pages: pages) }
        )
    }

    /// Saves the Adventure a PDF was read into, in the library also during a game (like
    /// `CreateAdventureIntent`). Each section is an entry: its title is the entry's name, its text
    /// the content. Every picture of the PDF becomes a Photo; the entry whose section holds a
    /// picture of the story ends with a line of links to those photos. The dice tables and lists
    /// of the sections that are tables become Tables, the stat blocks become Characters (the picture of a creature is its
    /// portrait). The levels with a picture and numbered rooms become Maps (the picture is the background, each room an
    /// entry). What became a Map, Table or Character is no text of the Adventure any more: it has an entry named like it
    /// whose content is the link (see `importedEntries`). The picture of a
    /// creature with no Character is a Photo the Adventure does not link. All the Photos of the import go into one Photo
    /// folder named like the PDF (a lone Photo stays at the top). Nothing is saved before this call, so a cancelled import
    /// leaves nothing behind. See `AdventurePdfSave` for the steps.
    /// - Returns: the Adventure's id, and what was made for the review: every Photo, Map, Character and Table with the
    ///   place it was found at, and the entries that hold text.
    @MainActor
    func importAdventure(
        _ content: PdfAdventureContent, progress: AdventurePdfProgressHandler? = nil,
        made: (@MainActor (AdventureReviewItem) -> Void)? = nil
    ) async -> AdventurePdfImportResult {
        var save = AdventurePdfSave(root: self, content: content, progress: progress, made: made)
        return await save.run()
    }

    /// The review of the import `session`. `pages` renders the pages of the PDF without loading the file again; without it
    /// each page loads the file.
    func makePdfReview(_ session: AdventurePdfReviewSession, pages: PdfPageSnapshotter? = nil) -> AdventurePdfReviewModel {
        AdventurePdfReviewModel(
            session: session,
            controller: AdventurePdfReviewController(root: self),
            loadPage: { [pdfRoot] page in
                if let pages { return await pages.snapshot(pageNumber: page, longSide: PdfPageSnapshot.reviewLongSide) }
                return await pdfRoot.pageSnapshot(of: session.pdfId, pageNumber: page)
            }
        )
    }

    /// The extractor of this module: an Adventure is analyzed from the names and texts of its entries.
    @MainActor
    var summaryExtractor: ImportedSummaryExtractor {
        ImportedSummaryExtractor(module: .adventure, itemController: itemController, editController: editController)
    }

    /// The text with a line of links at the end (the links alone when there is no text).
    static func entryContent(text: String, links: [String]) -> String {
        guard !links.isEmpty else { return text }
        let line = links.joined(separator: " · ")
        return text.isEmpty ? line : text + "\n\n" + line
    }

    /// A title of this many parts or more ("Ein 4-Seiten-Dungeon – Der Turm des Sturmrufers – Ein DS-Abenteuer von …") on the
    /// first page is the banner of the cover, the lines of its lettering put together, no name of a section.
    static let minimumCoverBannerParts = 3

    /// The section's title. A section without one (its title is a picture, or the text comes
    /// before the first title) or whose title is the banner of the cover (`firstPage` is the page of the cover) is named after its page.
    static func entryName(of section: AdventureTextSection, coverPage: Int? = nil) -> String {
        var title = AdventureTitleCase.normalized(section.title)
        if section.firstPage == coverPage, title.components(separatedBy: " – ").count >= minimumCoverBannerParts { title = "" }
        return title.isEmpty ? String(localized: "Page \(section.firstPage)", bundle: .module) : title
    }
}

#endif
