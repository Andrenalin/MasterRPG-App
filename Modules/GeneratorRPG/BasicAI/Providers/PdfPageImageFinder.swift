// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// An image a PDF page draws, with the place it is drawn at. The image object belongs to the
/// document, so the value is only good while the document lives, and only for the code that
/// reads that document (as `PDFDocument` itself, it is not thread safe).
struct PdfPlacedImage: @unchecked Sendable {
    /// 1-based.
    var page: Int
    /// Where the page shows it, in PDF coordinates (the origin is at the bottom left).
    var rect: CGRect
    var pixelWidth: Int
    var pixelHeight: Int
    /// The image object of the document. The same picture drawn on several pages is one object.
    var stream: CGPDFStreamRef
    /// The same for the same image object, whatever page or form draws it.
    var identity: UInt
    var hasMask: Bool

    /// The number of pixels; `Int.max` when the file claims more than an `Int` can count.
    var pixelArea: Int {
        let (area, overflow) = pixelWidth.multipliedReportingOverflow(by: pixelHeight)
        return overflow ? .max : area
    }
}

/// Finds the images of a PDF page and gets their pixels. General PDF code (the Adventure import
/// takes the pictures of an adventure with it).
///
/// `PdfEmbeddedImageExtractor` of the PDF module finds the portrait of a character sheet: the
/// largest image of the page's resources. This finds all images, also those in nested forms (a
/// layout program puts a page into a form), with the place they are drawn at, which tells the
/// section they belong to and what is written next to them.
///
/// The pixels: a plain JPEG (RGB or gray) is handed back as it is, the original with no loss.
/// Anything else (indexed or DeviceN colors, CMYK, JPEG 2000, a mask) is drawn from the page at the
/// size of the image's pixels, as a picture with a white background.
enum PdfPageImageFinder {
    /// Forms inside forms are followed this deep.
    static let maximumDepth = 6
    /// Longest side of a picture that is drawn from the page.
    static let maximumRenderedSide: CGFloat = 3000
    static let minimumRenderedSide: CGFloat = 400
    static let jpegQuality = 0.85
    /// Forms one page may draw, in total. A form can draw forms many times, so the depth limit alone does not bound the work.
    static let maximumForms = 20_000
    /// An image with more pixels than this is not copied to find out whether it repeats: its decoded stream would be huge.
    static let maximumKeyedPixels = 16_000_000

    // MARK: - Find

    /// The images `page` draws, with the place of each. `PDFPage` is not `Sendable`: call it where the document lives.
    static func images(on page: PDFPage, number: Int) -> [PdfPlacedImage] {
        guard let pageRef = page.pageRef else { return [] }
        let content = CGPDFContentStreamCreateWithPage(pageRef)
        let state = ScanState(number: number)
        scan(content, state: state)
        CGPDFContentStreamRelease(content)
        let bounds = PdfPageImage.bounds(of: page)
        let transform = PdfPageImage.readerTransform(of: page)
        // What is drawn outside of the page is not on it.
        return state.images.map { image in
            var upright = image
            upright.rect = image.rect.applying(transform)
            return upright
        }.filter { $0.rect.intersects(bounds) }
    }

    private final class ScanState {
        let number: Int
        var ctm = CGAffineTransform.identity
        var stack: [CGAffineTransform] = []
        var depth = 0
        var formsLeft = PdfPageImageFinder.maximumForms
        var images: [PdfPlacedImage] = []

        init(number: Int) {
            self.number = number
        }
    }

    private static func scan(_ content: CGPDFContentStreamRef, state: ScanState) {
        guard let table = CGPDFOperatorTableCreate() else { return }
        CGPDFOperatorTableSetCallback(table, "q") { _, info in
            guard let info else { return }
            let state = Unmanaged<ScanState>.fromOpaque(info).takeUnretainedValue()
            state.stack.append(state.ctm)
        }
        CGPDFOperatorTableSetCallback(table, "Q") { _, info in
            guard let info else { return }
            let state = Unmanaged<ScanState>.fromOpaque(info).takeUnretainedValue()
            if let saved = state.stack.popLast() { state.ctm = saved }
        }
        CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in
            guard let info else { return }
            let state = Unmanaged<ScanState>.fromOpaque(info).takeUnretainedValue()
            var values = [CGPDFReal](repeating: 0, count: 6)
            for index in (0..<6).reversed() {
                guard CGPDFScannerPopNumber(scanner, &values[index]) else { return }
            }
            let matrix = CGAffineTransform(a: values[0], b: values[1], c: values[2], d: values[3], tx: values[4], ty: values[5])
            // The new matrix is applied first, then the ones before it.
            state.ctm = matrix.concatenating(state.ctm)
        }
        CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in
            guard let info else { return }
            PdfPageImageFinder.handleDraw(scanner, state: Unmanaged<ScanState>.fromOpaque(info).takeUnretainedValue())
        }
        let scanner = CGPDFScannerCreate(content, table, Unmanaged.passUnretained(state).toOpaque())
        CGPDFScannerScan(scanner)
        CGPDFScannerRelease(scanner)
        CGPDFOperatorTableRelease(table)
    }

    /// `name Do`: draws an image, or a form (which has a content stream of its own).
    private static func handleDraw(_ scanner: CGPDFScannerRef, state: ScanState) {
        var namePointer: UnsafePointer<CChar>?
        let content = CGPDFScannerGetContentStream(scanner)
        guard CGPDFScannerPopName(scanner, &namePointer), let namePointer,
              let object = CGPDFContentStreamGetResource(content, "XObject", namePointer) else { return }
        var stream: CGPDFStreamRef?
        guard CGPDFObjectGetValue(object, .stream, &stream), let stream, let dictionary = CGPDFStreamGetDictionary(stream) else { return }
        var subtype: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(dictionary, "Subtype", &subtype), let subtype else { return }

        switch String(cString: subtype) {
        case "Image":
            var width: CGPDFInteger = 0
            var height: CGPDFInteger = 0
            guard CGPDFDictionaryGetInteger(dictionary, "Width", &width), CGPDFDictionaryGetInteger(dictionary, "Height", &height),
                  width > 0, height > 0 else { return }
            // A stencil is a shape that is painted in the current color, not a picture.
            var isStencil: CGPDFBoolean = 0
            if CGPDFDictionaryGetBoolean(dictionary, "ImageMask", &isStencil), isStencil != 0 { return }
            var mask: CGPDFObjectRef?
            let hasMask = CGPDFDictionaryGetObject(dictionary, "SMask", &mask) || CGPDFDictionaryGetObject(dictionary, "Mask", &mask)
            // The image is drawn in the unit square of the current matrix.
            let rect = CGRect(x: 0, y: 0, width: 1, height: 1).applying(state.ctm)
            state.images.append(PdfPlacedImage(
                page: state.number, rect: rect, pixelWidth: Int(clamping: width), pixelHeight: Int(clamping: height),
                stream: stream, identity: unsafeBitCast(object, to: UInt.self), hasMask: hasMask
            ))
        case "Form":
            // A form without resources of its own would use those of the page; none of the PDFs
            // read so far has one that draws an image.
            var resources: CGPDFDictionaryRef?
            guard state.depth < maximumDepth, state.formsLeft > 0,
                  CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources else { return }
            state.formsLeft -= 1
            let outerMatrix = state.ctm
            let outerStack = state.stack
            state.ctm = formMatrix(of: dictionary).concatenating(outerMatrix)
            state.depth += 1
            let form = CGPDFContentStreamCreateWithStream(stream, resources, content)
            scan(form, state: state)
            CGPDFContentStreamRelease(form)
            state.depth -= 1
            state.ctm = outerMatrix
            state.stack = outerStack
        default:
            return
        }
    }

    private static func formMatrix(of dictionary: CGPDFDictionaryRef) -> CGAffineTransform {
        var array: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dictionary, "Matrix", &array), let array, CGPDFArrayGetCount(array) == 6 else { return .identity }
        var values = [CGPDFReal](repeating: 0, count: 6)
        for index in 0..<6 {
            guard CGPDFArrayGetNumber(array, index, &values[index]) else { return .identity }
        }
        return CGAffineTransform(a: values[0], b: values[1], c: values[2], d: values[3], tx: values[4], ty: values[5])
    }

    // MARK: - Same picture

    /// A key for the pixels of the image: the same for two image objects that hold the same
    /// bytes (a layout program often writes a logo into the PDF once for every page). Only good
    /// within one run: the key is not stable across platforms or releases.
    static func contentKey(of image: PdfPlacedImage) -> UInt {
        // A picture this large is not copied (a compressed stream can decode to a huge size); it is its own object.
        guard image.pixelArea <= maximumKeyedPixels else { return image.identity }
        var format = CGPDFDataFormat.raw
        guard let data = CGPDFStreamCopyData(image.stream, &format) as Data?, !data.isEmpty else { return image.identity }
        var hasher = Hasher()
        hasher.combine(image.pixelWidth)
        hasher.combine(image.pixelHeight)
        hasher.combine(data)
        return UInt(bitPattern: hasher.finalize())
    }

    // MARK: - Pixels

    /// The picture as a JPEG file. Synchronous and CPU-bound: call it off the main actor, with the
    /// document the image was found in. `nil` when nothing can be drawn.
    static func jpegData(of image: PdfPlacedImage, on page: PDFPage) -> Data? {
        if let original = originalJpeg(of: image) { return original }
        let side = min(max(CGFloat(max(image.pixelWidth, image.pixelHeight)), minimumRenderedSide), maximumRenderedSide)
        guard let rendered = PdfPageImage.render(page, longSide: side, region: image.rect) else { return nil }
        return jpegData(from: rendered)
    }

    /// The bytes of the image object when it is a JPEG in a color space that needs no conversion.
    private static func originalJpeg(of image: PdfPlacedImage) -> Data? {
        // The file's own bytes, also for a picture with a soft mask or a Decode array: the pictures are read with OCR (the stat
        // blocks that are set as pictures), and what the page draws over a masked picture would be read with it. The mask only
        // changes how the Photo looks.
        guard let dictionary = CGPDFStreamGetDictionary(image.stream), let components = componentCount(of: dictionary), components == 1 || components == 3 else { return nil }
        var format = CGPDFDataFormat.raw
        guard let data = CGPDFStreamCopyData(image.stream, &format) as Data?, format == .jpegEncoded, !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              properties[kCGImagePropertyPixelWidth] as? Int == image.pixelWidth,
              properties[kCGImagePropertyPixelHeight] as? Int == image.pixelHeight else { return nil }
        return data
    }

    /// 1 for gray, 3 for RGB (also ICC based with that many components), `nil` for anything that
    /// is converted: indexed, CMYK, DeviceN, separations, or no color space.
    static func componentCount(of dictionary: CGPDFDictionaryRef) -> Int? {
        var name: UnsafePointer<CChar>?
        if CGPDFDictionaryGetName(dictionary, "ColorSpace", &name), let name {
            switch String(cString: name) {
            case "DeviceGray", "CalGray": return 1
            case "DeviceRGB", "CalRGB": return 3
            default: return nil
            }
        }
        var array: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dictionary, "ColorSpace", &array), let array, CGPDFArrayGetCount(array) >= 2,
              CGPDFArrayGetName(array, 0, &name), let name, String(cString: name) == "ICCBased" else { return nil }
        var profile: CGPDFStreamRef?
        var components: CGPDFInteger = 0
        guard CGPDFArrayGetStream(array, 1, &profile), let profile, let profileDictionary = CGPDFStreamGetDictionary(profile),
              CGPDFDictionaryGetInteger(profileDictionary, "N", &components) else { return nil }
        return Int(components)
    }

    static func jpegData(from image: CGImage) -> Data? {
        // A picture with no alpha channel: the page was drawn on white.
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let flat = context.makeImage() else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, flat, [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

#endif
