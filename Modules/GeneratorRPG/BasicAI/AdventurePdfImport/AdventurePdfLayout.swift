// @copyright André Trettin

import CoreGraphics
import Foundation

/// What PDFKit knows about one page: its lines, its pictures, and the text as the PDF itself
/// orders it (to check the result against).
struct AdventurePageLayout: Sendable, Equatable {
    var number: Int
    var size: CGSize
    var lines: [AdventureLayoutLine]
    /// Places where the page shows a picture or a character that is no text (PDFKit writes an
    /// object replacement character). Titles drawn as pictures are among them.
    var pictures: [CGRect]
    /// Pictures whose title Vision read (`AdventureImageText`): no picture title any more, but still
    /// where they are for the reading order (a logo beside a title band).
    var readPictures: [CGRect] = []
    /// `PDFPage.string`.
    var rawText: String
    /// Where the page draws its images (`PdfPageImageFinder`): maps, illustrations, logos.
    var images: [CGRect] = []
    /// Boxes the page draws around text (`PdfLayerBoxes`): stat blocks, side notes.
    var boxes: [CGRect] = []
    /// Text that stands on a picture, out of the flow of the text (`AdventurePictureLabels`).
    var labels: [AdventurePictureLabel] = []
}

#if !os(tvOS)

import PDFKit

/// Reads the lines of a PDF page with their places and fonts.
enum AdventurePdfPageReader {
    /// The layout of `page`: the lines built from the words of its text layer (`PdfLayerReader`,
    /// `PdfLayerLines`). `PDFPage` is not `Sendable`: call it where the document lives.
    static func layout(of page: PDFPage, number: Int) -> AdventurePageLayout {
        let layer = PdfLayerReader.page(page, number: number)
        return AdventurePageLayout(
            number: number, size: layer.size, lines: PdfLayerLines.lines(of: AdventureStatIcons.named(layer.words), boxes: layer.boxes), pictures: layer.pictures, rawText: layer.rawText,
            images: PdfPageImageFinder.images(on: page, number: number).map(\.rect), boxes: layer.boxes
        )
    }
}

#endif
