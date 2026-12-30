// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import PDFKit
import Testing

@testable import PdfRPG

/// The portrait of a character sheet is the largest image embedded in its first pages.
@Suite("PDF embedded image extractor")
struct PdfEmbeddedImageExtractorTests {
    static let page = CGRect(x: 0, y: 0, width: 595, height: 842)

    /// A gradient picture of `width` x `height` pixels.
    static func picture(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        let colors = [CGColor(red: 0.9, green: 0.2, blue: 0.1, alpha: 1), CGColor(red: 0.1, green: 0.3, blue: 0.8, alpha: 1)] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        return context.makeImage()!
    }

    /// A one-page PDF with the given pictures (each a rect on the page) and the text.
    static func pdf(pictures: [(image: CGImage, rect: CGRect)], text: String? = nil) -> PDFDocument {
        let data = NSMutableData()
        var box = page
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        for picture in pictures {
            context.draw(picture.image, in: picture.rect)
        }
        if let text {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text))
            context.textPosition = CGPoint(x: 40, y: 780)
            CTLineDraw(line, context)
        }
        context.endPDFPage()
        context.closePDF()
        return PDFDocument(data: data as Data)!
    }

    static func pixelSize(of data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (width, height)
    }

    @Test("The largest embedded picture is returned as an image of its own size")
    func largestPicture() throws {
        let document = Self.pdf(pictures: [
            (Self.picture(width: 200, height: 260), CGRect(x: 40, y: 500, width: 150, height: 195)),
            (Self.picture(width: 120, height: 120), CGRect(x: 300, y: 500, width: 90, height: 90)),
        ])

        let data = try #require(PdfEmbeddedImageExtractor.largestImageData(in: document))

        let size = try #require(Self.pixelSize(of: data))
        #expect(size.width == 200)
        #expect(size.height == 260)
    }

    @Test("A page with text only has no picture")
    func textOnly() {
        let document = Self.pdf(pictures: [], text: "Strength 14")
        #expect(PdfEmbeddedImageExtractor.largestImageData(in: document) == nil)
    }

    @Test("Icons under the minimum size are ignored")
    func icons() {
        let document = Self.pdf(pictures: [(Self.picture(width: 40, height: 40), CGRect(x: 40, y: 700, width: 40, height: 40))])
        #expect(PdfEmbeddedImageExtractor.largestImageData(in: document) == nil)
    }

    @Test("A picture in the shape of the page that covers it is a background")
    func background() {
        let document = Self.pdf(pictures: [(Self.picture(width: 595, height: 842), Self.page)])
        #expect(PdfEmbeddedImageExtractor.largestImageData(in: document) == nil)
    }

    @Test("A background is skipped and the portrait on top of it is found")
    func portraitOnBackground() throws {
        let document = Self.pdf(pictures: [
            (Self.picture(width: 595, height: 842), Self.page),
            (Self.picture(width: 180, height: 240), CGRect(x: 40, y: 500, width: 135, height: 180)),
        ])
        let data = try #require(PdfEmbeddedImageExtractor.largestImageData(in: document))
        #expect(Self.pixelSize(of: data)?.width == 180)
    }

    /// One flat color, `width` x `height` pixels.
    static func solidPicture(width: Int, height: Int, gray: CGFloat = 0) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        context.setFillColor(CGColor(gray: gray, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    @Test("A small portrait is found: the Call of Cthulhu sheets hold theirs as 76 x 111 pixels")
    func smallPortrait() throws {
        let document = Self.pdf(pictures: [(Self.picture(width: 76, height: 111), CGRect(x: 400, y: 640, width: 100, height: 146))])
        let data = try #require(PdfEmbeddedImageExtractor.largestImageData(in: document))
        #expect(Self.pixelSize(of: data)?.width == 76)
    }

    @Test("Banners and the slices a page decoration is cut into are no portrait, however large")
    func banners() throws {
        let document = Self.pdf(pictures: [
            (Self.picture(width: 732, height: 139), CGRect(x: 0, y: 700, width: 595, height: 113)),
            (Self.picture(width: 1170, height: 100), CGRect(x: 0, y: 600, width: 595, height: 50)),
            (Self.picture(width: 76, height: 111), CGRect(x: 400, y: 640, width: 100, height: 146)),
        ])
        let data = try #require(PdfEmbeddedImageExtractor.largestImageData(in: document))
        #expect(Self.pixelSize(of: data)?.width == 76)
    }

    @Test("A picture of one flat color is no portrait: the black background slice of a sheet was returned as the character's photo")
    func flatColor() throws {
        let document = Self.pdf(pictures: [
            (Self.solidPicture(width: 300, height: 400), CGRect(x: 40, y: 400, width: 225, height: 300)),
            (Self.picture(width: 76, height: 111), CGRect(x: 400, y: 640, width: 100, height: 146)),
        ])
        let data = try #require(PdfEmbeddedImageExtractor.largestImageData(in: document))
        #expect(Self.pixelSize(of: data)?.width == 76)

        let onlyFlat = Self.pdf(pictures: [(Self.solidPicture(width: 300, height: 400), CGRect(x: 40, y: 400, width: 225, height: 300))])
        #expect(PdfEmbeddedImageExtractor.largestImageData(in: onlyFlat) == nil)
    }

    @Test("A picture that declares more than a portrait needs is not decoded")
    func sizeLimit() {
        #expect(PdfEmbeddedImageExtractor.isWithinSizeLimit(pixelWidth: 4_000, pixelHeight: 6_000))
        #expect(!PdfEmbeddedImageExtractor.isWithinSizeLimit(pixelWidth: 8_000, pixelHeight: 8_000))
        #expect(!PdfEmbeddedImageExtractor.isWithinSizeLimit(pixelWidth: 20_000, pixelHeight: 100))
        #expect(!PdfEmbeddedImageExtractor.isWithinSizeLimit(pixelWidth: .max, pixelHeight: .max))
    }

    @Test("Shape and contrast rules")
    func rules() throws {
        #expect(PdfEmbeddedImageExtractor.isPortraitShaped(pixelWidth: 76, pixelHeight: 111))
        #expect(PdfEmbeddedImageExtractor.isPortraitShaped(pixelWidth: 300, pixelHeight: 200))
        #expect(!PdfEmbeddedImageExtractor.isPortraitShaped(pixelWidth: 732, pixelHeight: 139))
        #expect(!PdfEmbeddedImageExtractor.isPortraitShaped(pixelWidth: 13, pixelHeight: 1170))

        let gradient = try #require(Self.jpeg(Self.picture(width: 64, height: 64)))
        let black = try #require(Self.jpeg(Self.solidPicture(width: 64, height: 64)))
        let white = try #require(Self.jpeg(Self.solidPicture(width: 64, height: 64, gray: 1)))
        #expect(PdfEmbeddedImageExtractor.hasContrast(gradient))
        #expect(!PdfEmbeddedImageExtractor.hasContrast(black))
        #expect(!PdfEmbeddedImageExtractor.hasContrast(white))
    }

    static func jpeg(_ image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    @Test("Background detection needs the page's shape and its size")
    func backgroundRule() {
        let size = CGSize(width: 595, height: 842)
        #expect(PdfEmbeddedImageExtractor.isBackground(pixelWidth: 1190, pixelHeight: 1684, pageSize: size))
        #expect(!PdfEmbeddedImageExtractor.isBackground(pixelWidth: 800, pixelHeight: 800, pageSize: size))
        #expect(!PdfEmbeddedImageExtractor.isBackground(pixelWidth: 300, pixelHeight: 424, pageSize: size))
    }
}

#endif
