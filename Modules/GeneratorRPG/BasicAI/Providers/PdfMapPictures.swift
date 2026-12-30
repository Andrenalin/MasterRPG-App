// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import PDFKit

/// A large picture of a PDF page, as the page shows it.
public struct PdfPagePicture: Sendable {
    /// 1-based.
    public let page: Int
    /// A JPEG file.
    public let data: Data
    /// Something is drawn over it, as the title of a cover page.
    public let isPrintedOver: Bool
}

/// The pictures of a map book: every picture of every page that is large enough to be a map.
public enum PdfMapPictures {
    /// Least pixels of the shorter side.
    static let minimumSide = 300
    /// Longest side of a picture that is drawn from the page.
    static let maximumSide = 4000
    /// Most pictures of one book.
    static let maximumPictures = 200

    /// Empty for a file that is no PDF or is locked.
    ///
    /// Each picture is drawn from the page, not copied from the file: print PDFs hold theirs in print colors and pages are
    /// often turned.
    @concurrent
    public static func read(_ data: Data) async throws -> [PdfPagePicture] {
        guard let document = PDFDocument(data: data), !document.isLocked else { return [] }
        var pictures: [PdfPagePicture] = []
        // The background of the pages is one picture, repeated: kept once.
        var seen: Set<UInt> = []
        for index in 0..<document.pageCount where pictures.count < maximumPictures {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { continue }
            let images = PdfPageImageFinder.images(on: page, number: index + 1)
            for (order, image) in images.enumerated() where min(image.pixelWidth, image.pixelHeight) >= minimumSide {
                guard pictures.count < maximumPictures, seen.insert(PdfPageImageFinder.contentKey(of: image)).inserted else { continue }
                let side = min(max(image.pixelWidth, image.pixelHeight), maximumSide)
                guard let drawn = PdfPageImage.render(page, longSide: CGFloat(side), region: image.rect),
                      let jpeg = PdfPageImageFinder.jpegData(from: drawn) else { continue }
                let isPrintedOver = images.dropFirst(order + 1).contains { other in
                    let shared = other.rect.intersection(image.rect)
                    // A picture that only touches the edge of a neighbor is not printed over it.
                    return !shared.isNull && shared.width * shared.height > 0.05 * image.rect.width * image.rect.height
                }
                pictures.append(PdfPagePicture(page: index + 1, data: jpeg, isPrintedOver: isPrintedOver))
            }
        }
        return pictures
    }
}

#endif
