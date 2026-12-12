// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import PDFKit

/// A page of a PDF as a picture, with the size of the page in points. The review of "New Adventure from PDF" draws the
/// places it found over it.
public struct PdfPageSnapshot: Sendable {
    public let image: CGImage
    /// The media box of the page, in PDF points.
    public let size: CGSize

    public init(image: CGImage, size: CGSize) {
        self.image = image
        self.size = size
    }
}

public extension PdfPageImage {
    /// Page `number` (1-based) of `document` as a picture whose long side is `longSide` pixels; `nil` for a page that does
    /// not exist. Rendered off the caller's actor. `PDFDocument` is not `Sendable`; this only reads it.
    @concurrent
    static func snapshot(of document: PDFDocument, pageNumber number: Int, longSide: CGFloat = 1800) async -> PdfPageSnapshot? {
        guard number >= 1, let page = document.page(at: number - 1) else { return nil }
        let size = page.bounds(for: .mediaBox).size
        guard let image = render(page, longSide: longSide) else { return nil }
        return PdfPageSnapshot(image: image, size: size)
    }
}

#endif
