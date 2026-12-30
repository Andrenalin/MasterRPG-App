// @copyright André Trettin

import CoreGraphics
import Foundation
import NaturalLanguage

/// A number drawn in a coloured circle beside a heading: a book says with it who may learn a spell and from which level.
/// The text layer holds the number, but in a box as tall as the heading; the colour is read from the page's picture.
struct TablePdfMark: Sendable, Equatable {
    enum Shade: Sendable, Equatable {
        case white, grey, black
    }

    var value: Int
    var rect: CGRect
    var shade: Shade?

    /// The colour of the circle around a mark, from the brightness (0 black, 1 white) at points around its middle, given
    /// in PDF points from it; `nil` where no circle stands.
    static func shade(brightness: (_ x: CGFloat, _ y: CGFloat) -> CGFloat) -> Shade? {
        func point(_ degrees: CGFloat, _ radius: CGFloat) -> CGFloat {
            brightness(radius * cos(degrees * .pi / 180), radius * sin(degrees * .pi / 180))
        }
        // Above and below the digits, inside the circle.
        let inside = [60, 90, 120, 240, 270, 300].map { point($0, fillRadius) }.sorted()
        let fill = (inside[2] + inside[3]) / 2
        if fill < darkest { return .black }
        if fill < brightest { return .grey }
        // A white circle has a border; without one the number stands on the page by itself.
        let bordered = [45, 135, 225, 315].count { angle in
            stride(from: fillRadius, through: borderRadius, by: 0.25).contains { point(angle, $0) < brightest }
        }
        return bordered >= 3 ? .white : nil
    }

    /// The first line of a marked entry ("White 10, Grey 8"), written like the classes of a talent. The colours are named
    /// in the language of the PDF where the app knows it.
    static func line(of marks: [TablePdfMark], names: [Shade: String]) -> String {
        marks.compactMap { mark in mark.shade.flatMap { names[$0] }.map { "\($0) \(mark.value)" } }.joined(separator: ", ")
    }

    static let englishNames: [Shade: String] = [.white: "White", .grey: "Grey", .black: "Black"]

    static func names(forText text: String) -> [Shade: String] {
        NLLanguageRecognizer.dominantLanguage(for: text) == .german ? [.white: "Weiß", .grey: "Grau", .black: "Schwarz"] : englishNames
    }

    /// A list page marks a few dozen entries at most.
    static let maximumPerPage = 200

    private static let fillRadius: CGFloat = 6
    private static let borderRadius: CGFloat = 10
    private static let darkest: CGFloat = 0.3
    private static let brightest: CGFloat = 0.85
}

#if !os(tvOS)

import PDFKit

extension TablePdfMark {
    /// `mark` with the colour its circle has on `page`. `PDFPage` is not `Sendable`: call this where the document lives.
    static func shaded(_ mark: TablePdfMark, on page: PDFPage) -> TablePdfMark {
        let region = CGRect(x: mark.rect.midX - reach, y: mark.rect.midY - reach, width: reach * 2, height: reach * 2)
        let side = Int(reach * 2 * pixelsPerPoint)
        guard let image = PdfPageImage.render(page, longSide: CGFloat(side), region: region),
              image.width == side, image.height == side else { return mark }
        var pixels = [UInt8](repeating: 0, count: side * side)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard isDrawn else { return mark }
        var mark = mark
        mark.shade = shade { x, y in
            // The first row of the pixels is the top of the picture.
            let column = min(side - 1, max(0, Int((reach + x) * pixelsPerPoint)))
            let row = min(side - 1, max(0, Int((reach - y) * pixelsPerPoint)))
            return CGFloat(pixels[row * side + column]) / 255
        }
        return mark
    }

    private static let reach: CGFloat = 12
    private static let pixelsPerPoint: CGFloat = 4
}

#endif
