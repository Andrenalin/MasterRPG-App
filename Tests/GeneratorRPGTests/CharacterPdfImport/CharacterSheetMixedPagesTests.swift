// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import CoreText
import Foundation
import PDFKit
import Testing

@testable import GeneratorRPG

/// A sheet whose front has a text layer and whose back is a scan.
@Suite("Character sheet with a scanned page")
struct CharacterSheetMixedPagesTests {
    private static func draw(_ text: String, at point: CGPoint, size: CGFloat, in context: CGContext) {
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
        ))
        context.textPosition = point
        CTLineDraw(line, context)
    }

    /// The back side as a picture: large black words on white.
    private static func scan() throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: 1190, height: 1684, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1190, height: 1684))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        draw("GEWICHT:", at: CGPoint(x: 100, y: 1400), size: 56, in: context)
        draw("80", at: CGPoint(x: 560, y: 1400), size: 56, in: context)
        draw("ALTER:", at: CGPoint(x: 100, y: 1280), size: 56, in: context)
        draw("120", at: CGPoint(x: 560, y: 1280), size: 56, in: context)
        return try #require(context.makeImage())
    }

    private nonisolated static func sheet() throws -> sending PDFDocument {
        let data = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: data))
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        draw("Charakterbogen fuer Abenteurer und Helden", at: CGPoint(x: 50, y: 790), size: 14, in: context)
        draw("NAME:", at: CGPoint(x: 50, y: 700), size: 12, in: context)
        draw("Borin", at: CGPoint(x: 150, y: 700), size: 12, in: context)
        draw("VOLK:", at: CGPoint(x: 50, y: 680), size: 12, in: context)
        draw("Zwerg", at: CGPoint(x: 150, y: 680), size: 12, in: context)
        context.endPDFPage()
        context.beginPDFPage(nil)
        context.draw(try scan(), in: box)
        context.endPDFPage()
        context.closePDF()
        return try #require(PDFDocument(data: data as Data))
    }

    @Test("Each page is read its own way, so the scanned back is not lost")
    func scannedBackIsRead() async throws {
        let geometry = try await CharacterSheetGeometryReader.pairs(of: try Self.sheet())

        #expect(geometry.pairs.contains { $0.page == 1 })
        #expect(geometry.pairs.contains { $0.page == 2 })
    }
}
#endif
