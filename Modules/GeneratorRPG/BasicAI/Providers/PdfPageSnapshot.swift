// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import PDFKit

/// A page of a PDF as a picture, with the size of the page in points. The review of "New Adventure from PDF" draws the
/// places it found over it.
public struct PdfPageSnapshot: Sendable {
    public let image: CGImage
    /// The size of the page as it is shown, in PDF points.
    public let size: CGSize
    /// Where the page starts in the coordinates of the readers (`PdfPageImage.bounds(of:)`): places on the page are
    /// given from here.
    public let origin: CGPoint

    public init(image: CGImage, size: CGSize, origin: CGPoint = .zero) {
        self.image = image
        self.size = size
        self.origin = origin
    }

    /// Long side, in pixels, of the page picture the screen of an import shows while the PDF is read.
    public static let runLongSide: CGFloat = 1000
    /// Long side, in pixels, of the page picture the review shows (it is zoomed).
    public static let reviewLongSide: CGFloat = 1800

    /// Page `number` (1-based) of `document` rendered; `nil` for a page that does not exist. Reads the document, so the caller
    /// must be the only one using it.
    fileprivate static func render(_ document: PDFDocument, pageNumber number: Int, longSide: CGFloat) -> PdfPageSnapshot? {
        guard number >= 1, let page = document.page(at: number - 1) else { return nil }
        let bounds = PdfPageImage.bounds(of: page)
        guard let image = PdfPageImage.render(page, longSide: longSide) else { return nil }
        return PdfPageSnapshot(image: image, size: bounds.size, origin: bounds.origin)
    }
}

/// Renders pages of one PDF as many times as asked without loading the file again: the screen of an import shows the page
/// that is being read, page after page, and the review shows the page of each item. It owns its document: `PDFDocument` is not
/// thread safe, and as an actor it renders one page at a time, however many callers ask at once.
public actor PdfPageSnapshotter {
    private let document: PDFDocument

    public init(document: sending PDFDocument) {
        self.document = document
    }

    public var pageCount: Int { document.pageCount }

    /// Page `number` (1-based) as a picture whose long side is `longSide` pixels; `nil` for a page that does not exist, or when
    /// the caller was cancelled while it waited for its turn.
    public func snapshot(pageNumber number: Int, longSide: CGFloat = PdfPageSnapshot.runLongSide) -> PdfPageSnapshot? {
        guard !Task.isCancelled else { return nil }
        return PdfPageSnapshot.render(document, pageNumber: number, longSide: longSide)
    }
}

public extension PdfPageImage {
    /// Page `number` (1-based) of `document` as a picture whose long side is `longSide` pixels; `nil` for a page that does
    /// not exist. Rendered off the caller's actor. `PDFDocument` is not `Sendable`; this only reads it.
    @concurrent
    static func snapshot(of document: PDFDocument, pageNumber number: Int, longSide: CGFloat = PdfPageSnapshot.reviewLongSide) async -> PdfPageSnapshot? {
        PdfPageSnapshot.render(document, pageNumber: number, longSide: longSide)
    }
}

#endif
