// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Finds the picture of a character sheet: the largest image embedded in the first pages, which
/// on a sheet is the portrait.
///
/// It reads the images of the page's resources through CGPDF. JPEG and JPEG 2000 streams are
/// handed back as they are; other streams the PDF reader has already decoded are rebuilt as
/// 8-bit gray or RGB images and encoded as JPEG. Anything else (CMYK, indexed or masked colors,
/// other bit depths) is skipped, and so is an image that is too small for a portrait or looks
/// like a full-page background. A page without such an image gives `nil`: the character then has
/// no photo.
enum PdfEmbeddedImageExtractor {
    /// Least pixels of the shorter side; smaller images are icons and decorations. A portrait on a
    /// sheet is often small: the Call of Cthulhu sheets hold theirs as 76 x 111 pixels.
    static let minimumSide = 64
    /// Most pixels of one side, and in all, of an image that is decoded; 40 million pixels are about 160 MB.
    static let maximumSide = 12_000
    static let maximumPixels = 40_000_000
    /// Longest side over shortest side of a portrait at most. Banners, rules and the slices a
    /// designer cuts a page decoration into (732 x 139, 13 x 1170) are more elongated.
    static let maximumAspect = 2.5
    /// A picture whose gray values vary less than this (standard deviation, 0...255) is one flat
    /// color: a slice of a background or a shadow, not a photo.
    static let minimumContrast = 6.0
    /// Pages that are searched.
    static let pageLimit = 3
    /// An image whose shape matches the page's within this share, and whose pixels cover this
    /// share of the page's area in points, is taken for a background.
    static let backgroundAspectTolerance = 0.03
    static let backgroundCoverage = 0.8

    struct Candidate: Equatable {
        let data: Data
        let pixelWidth: Int
        let pixelHeight: Int
        var area: Int { Self.product(pixelWidth, pixelHeight) }

        /// `first * second`, or `Int.max` when a file claims sizes whose product no `Int` holds.
        static func product(_ first: Int, _ second: Int) -> Int {
            let (result, overflow) = first.multipliedReportingOverflow(by: second)
            return overflow ? .max : result
        }
    }

    /// The JPEG or JPEG 2000 bytes of the largest suitable image, or `nil`. Synchronous and
    /// CPU-bound: call it off the main actor.
    ///
    /// A cancelled task ends the search and the best image so far is returned (`nil` if there is none yet): the result of a
    /// cancelled call is not to be used, so a caller checks `Task.checkCancellation()` after it before it saves anything.
    static func largestImageData(in document: PDFDocument, pageLimit: Int = Self.pageLimit) -> Data? {
        guard let pdf = document.documentRef, pdf.numberOfPages > 0 else { return nil }
        var best: Candidate?
        for pageNumber in 1...min(pageLimit, pdf.numberOfPages) {
            guard !Task.isCancelled, let page = pdf.page(at: pageNumber) else { break }
            for candidate in candidates(on: page, largerThan: best?.area ?? 0) where candidate.area > (best?.area ?? 0) {
                best = candidate
            }
        }
        return best?.data
    }

    // MARK: - Page

    /// Only images with more than `minimumArea` pixels are decoded: a smaller one cannot be taken.
    private static func candidates(on page: CGPDFPage, largerThan minimumArea: Int) -> [Candidate] {
        guard let pageDictionary = page.dictionary else { return [] }
        var resources: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(pageDictionary, "Resources", &resources), let resources else { return [] }
        var xObjects: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(resources, "XObject", &xObjects), let xObjects else { return [] }

        let box = page.getBoxRect(.mediaBox)
        // The callback gets a raw pointer: a class box, not `&array`, which would pass the
        // array's element storage instead of the array.
        let collector = StreamCollector()
        CGPDFDictionaryApplyBlock(xObjects, { _, object, info in
            var stream: CGPDFStreamRef?
            if CGPDFObjectGetValue(object, .stream, &stream), let stream, let info {
                Unmanaged<StreamCollector>.fromOpaque(info).takeUnretainedValue().streams.append(stream)
            }
            return true
        }, Unmanaged.passUnretained(collector).toOpaque())

        return collector.streams.compactMap { candidate(from: $0, pageSize: box.size, largerThan: minimumArea) }
    }

    private final class StreamCollector {
        var streams: [CGPDFStreamRef] = []
    }

    private static func candidate(from stream: CGPDFStreamRef, pageSize: CGSize, largerThan minimumArea: Int) -> Candidate? {
        guard let dictionary = CGPDFStreamGetDictionary(stream) else { return nil }
        var subtype: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(dictionary, "Subtype", &subtype), let subtype, String(cString: subtype) == "Image" else { return nil }
        var width: CGPDFInteger = 0
        var height: CGPDFInteger = 0
        guard CGPDFDictionaryGetInteger(dictionary, "Width", &width), CGPDFDictionaryGetInteger(dictionary, "Height", &height) else { return nil }
        let pixelWidth = Int(clamping: width)
        let pixelHeight = Int(clamping: height)
        guard min(pixelWidth, pixelHeight) >= minimumSide,
              Candidate.product(pixelWidth, pixelHeight) > minimumArea,
              isPortraitShaped(pixelWidth: pixelWidth, pixelHeight: pixelHeight),
              !isBackground(pixelWidth: pixelWidth, pixelHeight: pixelHeight, pageSize: pageSize),
              // Before anything is copied, which inflates the whole stream.
              isWithinSizeLimit(pixelWidth: pixelWidth, pixelHeight: pixelHeight) else { return nil }

        var format = CGPDFDataFormat.raw
        guard let data = CGPDFStreamCopyData(stream, &format) as Data?, !data.isEmpty else { return nil }
        let candidate: Candidate
        switch format {
        case .jpegEncoded:
            // CMYK (and Indexed) JPEGs are skipped like their raw counterparts: ImageIO does not
            // apply the PDF's own rules for their inverted values, and the result is black.
            guard hasRgbOrGrayColorSpace(dictionary, mayBeMissing: false),
                  isDecodable(data, pixelWidth: pixelWidth, pixelHeight: pixelHeight) else { return nil }
            candidate = Candidate(data: data, pixelWidth: pixelWidth, pixelHeight: pixelHeight)
        case .JPEG2000:
            // The photo is stored as a .jpg file, so JPEG 2000 is converted. A JPEG 2000 stream
            // may leave the color space to the codestream.
            guard hasRgbOrGrayColorSpace(dictionary, mayBeMissing: true),
                  isDecodable(data, pixelWidth: pixelWidth, pixelHeight: pixelHeight),
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let jpeg = jpegData(from: image) else { return nil }
            candidate = Candidate(data: jpeg, pixelWidth: pixelWidth, pixelHeight: pixelHeight)
        case .raw:
            guard let jpeg = jpegData(fromRaw: data, dictionary: dictionary, pixelWidth: pixelWidth, pixelHeight: pixelHeight) else { return nil }
            candidate = Candidate(data: jpeg, pixelWidth: pixelWidth, pixelHeight: pixelHeight)
        @unknown default:
            return nil
        }
        return hasContrast(candidate.data) ? candidate : nil
    }

    /// Whether an image of this size is small enough to decode as a portrait: a PDF can declare any size.
    static func isWithinSizeLimit(pixelWidth: Int, pixelHeight: Int) -> Bool {
        max(pixelWidth, pixelHeight) <= maximumSide && Candidate.product(pixelWidth, pixelHeight) <= maximumPixels
    }

    /// Whether an image of this size has a portrait's shape and not a banner's or a slice's.
    static func isPortraitShaped(pixelWidth: Int, pixelHeight: Int) -> Bool {
        let longSide = Double(max(pixelWidth, pixelHeight))
        let shortSide = Double(min(pixelWidth, pixelHeight))
        guard shortSide > 0 else { return false }
        return longSide / shortSide <= maximumAspect
    }

    /// Whether the image's color space is gray or RGB (also ICC based with 1 or 3 components).
    private static func hasRgbOrGrayColorSpace(_ dictionary: CGPDFDictionaryRef, mayBeMissing: Bool) -> Bool {
        var object: CGPDFObjectRef?
        guard CGPDFDictionaryGetObject(dictionary, "ColorSpace", &object) else { return mayBeMissing }
        return componentCount(of: dictionary) != nil
    }

    /// Whether the picture is more than one flat color. Looks at a small version of it.
    static func hasContrast(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 32,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return false }
        let width = thumbnail.width
        let height = thumbnail.height
        var gray = [UInt8](repeating: 255, count: width * height)
        let drawn = gray.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.draw(thumbnail, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn, !gray.isEmpty else { return false }
        let mean = gray.reduce(0.0) { $0 + Double($1) } / Double(gray.count)
        let variance = gray.reduce(0.0) { $0 + (Double($1) - mean) * (Double($1) - mean) } / Double(gray.count)
        return variance.squareRoot() >= minimumContrast
    }

    /// Whether an image of this size is probably the page's background: the page's shape, and
    /// about as many pixels as the page has points.
    static func isBackground(pixelWidth: Int, pixelHeight: Int, pageSize: CGSize) -> Bool {
        guard pageSize.width > 0, pageSize.height > 0, pixelHeight > 0 else { return false }
        let imageAspect = Double(pixelWidth) / Double(pixelHeight)
        let pageAspect = pageSize.width / pageSize.height
        guard abs(imageAspect - pageAspect) / pageAspect <= backgroundAspectTolerance else { return false }
        return Double(Candidate.product(pixelWidth, pixelHeight)) >= backgroundCoverage * pageSize.width * pageSize.height
    }

    // MARK: - Pixels

    private static func isDecodable(_ data: Data, pixelWidth: Int, pixelHeight: Int) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return false }
        return width == pixelWidth && height == pixelHeight
    }

    /// 8-bit DeviceGray, DeviceRGB or ICC-based gray and RGB samples as a JPEG.
    private static func jpegData(fromRaw data: Data, dictionary: CGPDFDictionaryRef, pixelWidth: Int, pixelHeight: Int) -> Data? {
        var bits: CGPDFInteger = 0
        guard CGPDFDictionaryGetInteger(dictionary, "BitsPerComponent", &bits), bits == 8 else { return nil }
        // A mask or a color key the samples would have to be combined with.
        var mask: CGPDFObjectRef?
        guard !CGPDFDictionaryGetObject(dictionary, "SMask", &mask), !CGPDFDictionaryGetObject(dictionary, "Mask", &mask) else { return nil }
        guard let components = componentCount(of: dictionary),
              data.count >= Candidate.product(Candidate.product(pixelWidth, pixelHeight), components) else { return nil }

        let colorSpace: CGColorSpace
        switch components {
        case 1: colorSpace = CGColorSpaceCreateDeviceGray()
        case 3: colorSpace = CGColorSpaceCreateDeviceRGB()
        default: return nil
        }
        guard let provider = CGDataProvider(data: data as CFData),
              let image = CGImage(
                width: pixelWidth,
                height: pixelHeight,
                bitsPerComponent: 8,
                bitsPerPixel: 8 * components,
                bytesPerRow: pixelWidth * components,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else { return nil }
        return jpegData(from: image)
    }

    private static func jpegData(from image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// 1 for DeviceGray, 3 for DeviceRGB, and for an ICC-based space its `N` when that is 1 or 3;
    /// `nil` for anything else (CMYK, Indexed, Separation, ...).
    private static func componentCount(of dictionary: CGPDFDictionaryRef) -> Int? {
        var name: UnsafePointer<CChar>?
        if CGPDFDictionaryGetName(dictionary, "ColorSpace", &name), let name {
            switch String(cString: name) {
            case "DeviceGray", "G": return 1
            case "DeviceRGB", "RGB": return 3
            default: return nil
            }
        }
        var array: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dictionary, "ColorSpace", &array), let array,
              CGPDFArrayGetCount(array) >= 2 else { return nil }
        var kind: UnsafePointer<CChar>?
        guard CGPDFArrayGetName(array, 0, &kind), let kind, String(cString: kind) == "ICCBased" else { return nil }
        var profile: CGPDFStreamRef?
        guard CGPDFArrayGetStream(array, 1, &profile), let profile, let profileDictionary = CGPDFStreamGetDictionary(profile) else { return nil }
        var count: CGPDFInteger = 0
        guard CGPDFDictionaryGetInteger(profileDictionary, "N", &count), count == 1 || count == 3 else { return nil }
        return Int(count)
    }
}

#endif
