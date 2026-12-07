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
    @concurrent
    public static func read(_ document: PDFDocument, text: AdventureText, classification: AdventureClassification) async throws -> [AdventurePicture] {
        try read(PdfPageTextReader.ReadOnlyDocument(document: document), text: text, classification: classification)
    }

    static func read(_ readOnly: PdfPageTextReader.ReadOnlyDocument, text: AdventureText, classification: AdventureClassification) throws -> [AdventurePicture] {
        let document = readOnly.document
        var placed: [PdfPlacedImage] = []
        var pages: [Int: AdventureImageSelection.Page] = [:]
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { continue }
            let number = index + 1
            pages[number] = AdventureImageSelection.Page(size: page.bounds(for: .mediaBox).size, blockCount: 0)
            placed += PdfPageImageFinder.images(on: page, number: number)
        }
        for section in text.sections {
            for region in section.regions { pages[region.page]?.blockCount += 1 }
        }
        // Two image objects with the same bytes are the same picture. Only the images that can
        // become pictures are read for that.
        var keys: [UInt: UInt] = [:]
        let slots = placed.enumerated().map { index, image in
            var slot = AdventureImageSelection.Slot(
                index: index, page: image.page, rect: image.rect,
                pixelWidth: image.pixelWidth, pixelHeight: image.pixelHeight, identity: image.identity
            )
            if AdventureImageSelection.isLargeEnough(slot) {
                if keys[image.identity] == nil { keys[image.identity] = PdfPageImageFinder.contentKey(of: image) }
                slot.identity = keys[image.identity] ?? image.identity
            }
            return slot
        }
        var pictures: [AdventurePicture] = []
        for slot in AdventureImageSelection.select(slots, pages: pages).prefix(maximumCount) {
            try Task.checkCancellation()
            guard let page = document.page(at: slot.page - 1), let data = PdfPageImageFinder.jpegData(of: placed[slot.index], on: page) else { continue }
            let placement = AdventurePictureAssignment.placement(of: slot.rect, page: slot.page, in: text, classification: classification)
            pictures.append(AdventurePicture(
                page: slot.page, name: placement.name, caption: placement.caption, sectionIndex: placement.sectionIndex,
                use: placement.use, pixelWidth: slot.pixelWidth, pixelHeight: slot.pixelHeight, data: data
            ))
        }
        return pictures
    }

    /// `pictures` with the name of the PDF in front of every name and a number behind a name that
    /// comes again: "Asche der Drachen – Gruft", "Asche der Drachen – Gruft 2".
    public static func named(_ pictures: [AdventurePicture], pdfName: String) -> [AdventurePicture] {
        let names = AdventurePictureAssignment.finalNames(pictures.map(\.name), pdfName: pdfName)
        return zip(pictures, names).map { picture, name in
            var named = picture
            named.name = name
            return named
        }
    }
}

#endif
