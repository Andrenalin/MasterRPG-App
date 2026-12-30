// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import CoreText
import Foundation
import PDFKit
import Testing

@testable import GeneratorRPG

/// Pages whose media box does not start at (0,0) or that are turned: rendering them moved the content off the picture.
@Suite("PDF page geometry")
struct PdfPageGeometryTests {
    private static let offsetBox = CGRect(x: 100, y: 50, width: 100, height: 200)
    /// A black square in the upper part of the offset box.
    private static let offsetMark = CGRect(x: 110, y: 200, width: 30, height: 20)

    private func document(box: CGRect, draw: (CGContext) -> Void) throws -> PDFDocument {
        let data = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: data))
        var mediaBox = box
        let context = try #require(CGContext(consumer: consumer, mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        draw(context)
        context.endPDFPage()
        context.closePDF()
        return try #require(PDFDocument(data: data as Data))
    }

    private func markedPage(box: CGRect, mark: CGRect) throws -> (document: PDFDocument, page: PDFPage) {
        let document = try document(box: box) { context in
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(mark)
        }
        return (document, try #require(document.page(at: 0)))
    }

    /// The rectangle of the dark pixels of `image`, the origin at the bottom left; `.null` when there is none.
    private func darkRect(of image: CGImage) throws -> CGRect {
        let width = image.width
        let height = image.height
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = try #require(context.data).bindMemory(to: UInt8.self, capacity: width * height * 4)
        var minX = width, minRow = height, maxX = -1, maxRow = -1
        for row in 0..<height {
            for x in 0..<width where pixels[(row * width + x) * 4] < 128 {
                minX = min(minX, x)
                maxX = max(maxX, x)
                minRow = min(minRow, row)
                maxRow = max(maxRow, row)
            }
        }
        guard maxX >= 0 else { return .null }
        return CGRect(x: minX, y: height - 1 - maxRow, width: maxX - minX + 1, height: maxRow - minRow + 1)
    }

    private func isClose(_ first: CGRect, _ second: CGRect, tolerance: CGFloat = 2) -> Bool {
        abs(first.minX - second.minX) <= tolerance && abs(first.minY - second.minY) <= tolerance
            && abs(first.maxX - second.maxX) <= tolerance && abs(first.maxY - second.maxY) <= tolerance
    }

    @Test("A page with an offset media box is drawn where it stands")
    func offsetMediaBox() throws {
        let marked = try markedPage(box: Self.offsetBox, mark: Self.offsetMark)

        let image = try #require(PdfPageImage.render(marked.page, longSide: 400))

        #expect(PdfPageImage.bounds(of: marked.page) == CGRect(origin: .zero, size: Self.offsetBox.size))
        #expect(Self.offsetMark.applying(PdfPageImage.readerTransform(of: marked.page)) == CGRect(x: 10, y: 150, width: 30, height: 20))
        let expected = CGRect(x: 20, y: 300, width: 60, height: 40)
        let dark = try darkRect(of: image)
        #expect(isClose(dark, expected), "\(dark)")
    }

    @Test("A region of an offset page is that part of the page")
    func regionOfOffsetPage() throws {
        let marked = try markedPage(box: Self.offsetBox, mark: Self.offsetMark)

        let region = Self.offsetMark.applying(PdfPageImage.readerTransform(of: marked.page))
        let image = try #require(PdfPageImage.render(marked.page, longSide: 300, region: region))

        let dark = try darkRect(of: image)
        #expect(isClose(dark, CGRect(x: 0, y: 0, width: image.width, height: image.height)))
    }

    @Test("A turned page is drawn upright, and its places are turned with it", arguments: [90, 180, 270])
    func rotatedPage(rotation: Int) throws {
        let mark = CGRect(x: 30, y: 150, width: 40, height: 30)
        let marked = try markedPage(box: CGRect(x: 0, y: 0, width: 100, height: 200), mark: mark)
        marked.page.rotation = rotation

        let bounds = PdfPageImage.bounds(of: marked.page)
        let image = try #require(PdfPageImage.render(marked.page, longSide: 400))

        #expect(bounds.size == (rotation == 180 ? CGSize(width: 100, height: 200) : CGSize(width: 200, height: 100)))
        #expect(image.width == Int(bounds.width * 2) && image.height == Int(bounds.height * 2))
        let turned = mark.applying(PdfPageImage.readerTransform(of: marked.page))
        #expect(bounds.contains(turned))
        let expected = CGRect(x: turned.minX * 2, y: turned.minY * 2, width: turned.width * 2, height: turned.height * 2)
        let dark = try darkRect(of: image)
        #expect(isClose(dark, expected), "\(dark) instead of \(expected)")
    }

    @Test("The words of a turned page stand where they are shown")
    func wordsOfRotatedPage() throws {
        let document = try document(box: CGRect(x: 0, y: 0, width: 300, height: 400)) { context in
            let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: "Abenteuer", attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
            ))
            context.textPosition = CGPoint(x: 40, y: 320)
            CTLineDraw(line, context)
        }
        let page = try #require(document.page(at: 0))
        let plain = try #require(PdfLayerReader.words(of: page).words.first)

        page.rotation = 90
        let turned = try #require(PdfLayerReader.words(of: page).words.first)

        #expect(turned.text == plain.text)
        #expect(isClose(turned.rect, plain.rect.applying(PdfPageImage.readerTransform(of: page)), tolerance: 0.5))
        #expect(PdfPageImage.bounds(of: page).contains(turned.rect))
    }
}

@Suite("PDF reader limits")
struct PdfReaderLimitTests {
    @Test("A long page is read in pieces that lose nothing")
    func pieces() {
        let paragraph = String(repeating: "Die Abenteurer erreichen den alten Turm. ", count: 30)
        let text = [paragraph, paragraph, paragraph].joined(separator: "\n\n")

        let pieces = PdfContentExtractor.pieces(of: text, maxCharacters: 1_500)

        #expect(pieces.count > 1)
        #expect(pieces.allSatisfy { $0.count <= 1_500 })
        #expect(pieces.joined(separator: " ").split(whereSeparator: \.isWhitespace) == text.split(whereSeparator: \.isWhitespace))
    }

    @Test("A short page is one piece")
    func onePiece() {
        #expect(PdfContentExtractor.pieces(of: "Kurz.", maxCharacters: 100) == ["Kurz."])
        #expect(PdfContentExtractor.pieces(of: "", maxCharacters: 100).isEmpty)
    }

    @Test("The answer of the extractor gets more room than its input")
    func outputHeadroom() {
        let characters = PdfContentExtractor.defaultPageCharacters
        let response = PdfContentExtractor.responseTokenLimit(forPageText: String(repeating: "a", count: characters))

        #expect(response > characters / FoundationModelInputLimiter.charactersPerToken)
    }

    @Test("A page that draws too many shapes has no boxes")
    func boxCap() {
        let shapes = (0...PdfLayerBoxes.maximumShapes).map { CGRect(x: CGFloat($0) * 4, y: 0, width: 1, height: 1) }

        #expect(PdfLayerBoxes.boxes(of: shapes, pageSize: CGSize(width: 1_000_000, height: 1_000)).isEmpty)
        #expect(PdfLayerBoxes.boxes(of: Array(shapes.prefix(10)), pageSize: CGSize(width: 1_000, height: 1_000)).count == 10)
    }

    @Test("Sizes a file claims do not overflow")
    func hugePictures() {
        let huge = AdventurePicture(page: 1, name: "a", use: .map(map: 0), pixelWidth: 4_000_000_000, pixelHeight: 4_000_000_000, data: Data())
        let small = AdventurePicture(page: 1, name: "b", use: .map(map: 0), pixelWidth: 10, pixelHeight: 10, data: Data())

        #expect(huge.pixelArea == .max)
        #expect(AdventureMapReader.largestPicture(ofMap: 0, in: [small, huge])?.index == 1)
    }

    @Test("A word inside another word names no kind of picture", arguments: ["Plant", "no map", "It is not a map", "Planet"])
    func noSubstringKinds(answer: String) {
        #expect(PdfPictureKind.kind(fromAnswer: answer) == nil)
    }

    @Test("Plurals and the word after a denial still name a kind")
    func wholeWords() {
        #expect(PdfPictureKind.kind(fromAnswer: "Two maps.") == .map)
        #expect(PdfPictureKind.kind(fromAnswer: "Not a map, a monster") == .creature)
    }
}

#endif
