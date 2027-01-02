// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import PDFKit

/// "New Adventure from PDF", phase 3: the pictures of the PDF.
///
/// 1. `PdfPageImageFinder`: every image of every page, with the place it is drawn at.
/// 2. `AdventureImageSelection`: the pictures among them, not the layout (frames, logos, parchment).
/// 3. `AdventurePictureAssignment`: the section each picture sits in, its name, what it is for.
/// 4. The pixels of each, as a JPEG file.
public enum AdventurePdfPictures {
    /// Most pictures taken; the first in reading order. A guard against a PDF that is a sheet of
    /// thousands of small tiles.
    public static let maximumCount = 150

    /// The pictures of `document`, in reading order. `text` and `classification` come from the
    /// text phases of the same document. The names have no PDF name in front yet (see `named(_:pdfName:)`).
    /// `PDFDocument` is not `Sendable`; this only reads it.
    /// - Parameter including: tells which pictures are taken, by what they are for; `nil` takes all. A reader that
    ///   needs the pictures of the maps only (`AdventureMapReader`) does not wait for the others to be extracted.
    /// - Parameter progress: told after each page that is searched and each picture that is taken;
    ///   see `AdventurePdfProgress`.
    @concurrent
    public static func read(
        _ document: PDFDocument, text: AdventureText, classification: AdventureClassification,
        including: (@Sendable (AdventurePictureUse) -> Bool)? = nil,
        progress: AdventurePdfProgressHandler? = nil
    ) async throws -> [AdventurePicture] {
        try await read(PdfPageTextReader.ReadOnlyDocument(document: document), text: text, classification: classification, including: including, progress: progress)
    }

    static func read(
        _ readOnly: PdfPageTextReader.ReadOnlyDocument, text: AdventureText, classification: AdventureClassification,
        including: (@Sendable (AdventurePictureUse) -> Bool)? = nil,
        progress: AdventurePdfProgressHandler? = nil
    ) async throws -> [AdventurePicture] {
        let document = readOnly.document
        var placed: [PdfPlacedImage] = []
        var pages: [Int: AdventureImageSelection.Page] = [:]
        await progress?(AdventurePdfProgress(step: .findingPictures, completed: 0, total: document.pageCount))
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            var onPage = 0
            if let page = document.page(at: index) {
                let number = index + 1
                pages[number] = AdventureImageSelection.Page(size: PdfPageImage.bounds(of: page).size, blockCount: 0)
                // The tiles a page is printed with are no pictures.
                let images = PdfScannedPage.isTiled(page) ? [] : PdfPageImageFinder.images(on: page, number: number)
                onPage = images.count
                placed += images
            }
            await progress?(AdventurePdfProgress(
                step: .findingPictures, completed: index + 1, total: document.pageCount, page: index + 1, highlight: .pictures(onPage)
            ))
        }
        for section in text.sections {
            for region in section.regions { pages[region.page]?.blockCount += 1 }
        }
        // Two image objects with the same bytes are the same picture. Only the images that can
        // become pictures are read for that.
        var keys: [UInt: UInt] = [:]
        var slots: [AdventureImageSelection.Slot] = []
        slots.reserveCapacity(placed.count)
        for (index, image) in placed.enumerated() {
            // Reading the bytes of a picture is the long part of this loop: it checks for a cancel before each one.
            try Task.checkCancellation()
            var slot = AdventureImageSelection.Slot(
                index: index, page: image.page, rect: image.rect,
                pixelWidth: image.pixelWidth, pixelHeight: image.pixelHeight, identity: image.identity
            )
            if AdventureImageSelection.isLargeEnough(slot) {
                if keys[image.identity] == nil { keys[image.identity] = PdfPageImageFinder.contentKey(of: image) }
                slot.identity = keys[image.identity] ?? image.identity
            }
            slots.append(slot)
        }
        var pictures: [AdventurePicture] = []
        // What each is for is known from where it is, before its pixels are read.
        var standaloneMaps = 0
        let chosen = Array(AdventureImageSelection.select(slots, pages: pages).prefix(maximumCount)).compactMap { slot -> (AdventureImageSelection.Slot, AdventurePictureAssignment.Placement)? in
            let placement = AdventurePictureAssignment.placement(
                of: slot.rect, page: slot.page, in: text, classification: classification, standaloneMaps: standaloneMaps
            )
            // A map that no text group of the PDF goes with takes the next index after the groups.
            if case .map(let map) = placement.use, map >= classification.maps.count { standaloneMaps += 1 }
            // The picture of a stat block is no photo: its text became the values of the Character.
            if placement.isStatBlockPicture { return nil }
            return including?(placement.use) ?? true ? (slot, placement) : nil
        }
        await progress?(AdventurePdfProgress(step: .extractingPictures, completed: 0, total: chosen.count))
        for (done, (slot, placement)) in chosen.enumerated() {
            try Task.checkCancellation()
            var taken: Data?
            if let page = document.page(at: slot.page - 1), let data = PdfPageImageFinder.jpegData(of: placed[slot.index], on: page) {
                taken = data
                pictures.append(AdventurePicture(
                    page: slot.page, name: placement.name, caption: placement.caption, sectionIndex: placement.sectionIndex,
                    use: placement.use, pixelWidth: slot.pixelWidth, pixelHeight: slot.pixelHeight, data: data,
                    bounds: slot.rect, levelName: placement.levelName
                ))
            }
            await progress?(AdventurePdfProgress(
                step: .extractingPictures, completed: done + 1, total: chosen.count, page: slot.page, highlight: taken.map { .picture($0) }
            ))
        }
        return pictures
    }

    /// `pictures` with the name of the PDF in front of every name and a number behind a name that
    /// comes again: "Asche der Drachen – Gruft", "Asche der Drachen – Gruft 2".
    public static func named(_ pictures: [AdventurePicture], pdfName: String) -> [AdventurePicture] {
        let names = AdventurePictureAssignment.finalNames(pictures.map(\.name), pdfName: pdfName, levelNames: pictures.map(\.levelName))
        return zip(pictures, names).map { picture, name in
            var named = picture
            named.name = name
            return named
        }
    }
}

#endif
