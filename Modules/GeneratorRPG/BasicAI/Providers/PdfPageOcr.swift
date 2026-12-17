// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import PDFKit
import Vision

/// A page of a PDF, or a part of it, as a picture. General PDF code: the Character import reads
/// scanned sheets with it, the Adventure import reads titles that the PDF draws as pictures or
/// outlines.
public enum PdfPageImage {
    /// `page` as a picture with a white background. The long side of the rendered area is
    /// `longSide` pixels.
    /// - Parameter region: the part of the page to render, in PDF coordinates (the origin is at the
    ///   bottom left, as for `PDFPage.bounds`). `nil` renders the whole media box.
    public static func render(_ page: PDFPage, longSide: CGFloat = 2600, region: CGRect? = nil) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        let area = region.map { $0.intersection(bounds) } ?? bounds
        guard !area.isNull, area.width > 0, area.height > 0 else { return nil }
        let scale = longSide / max(area.width, area.height)
        let width = Int((area.width * scale).rounded())
        let height = Int((area.height * scale).rounded())
        guard width > 0, height > 0, let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -area.minX, y: -area.minY)
        // Content outside the area is cut by the context.
        page.draw(with: .mediaBox, to: context)
        return context.makeImage()
    }
}

/// A line of text Vision found in a picture.
public struct PdfRecognizedLine: Sendable, Equatable {
    public let text: String
    /// Where the line is in the picture: 0...1 of its width and height, the origin at the bottom
    /// left (Vision's, and a PDF page's).
    public let rect: CGRect
    /// 0...1.
    public let confidence: Float

    public init(text: String, rect: CGRect, confidence: Float) {
        self.text = text
        self.rect = rect
        self.confidence = confidence
    }
}

/// Reads the text of a picture with Vision.
public enum PdfTextRecognizer {
    public enum Quality: Sendable {
        /// Slower, better with small and unusual type.
        case accurate
        /// Several times faster; enough for large type such as titles.
        case fast
    }

    /// - Parameter correctsLanguage: `false` reads the characters as they are, with no help of a language model: a lone number
    ///   ("15" in a stat block icon) is dropped or turned into a word by the correction.
    public static func lines(in image: CGImage, quality: Quality = .accurate, correctsLanguage: Bool = true) async throws -> [PdfRecognizedLine] {
        lines(of: try await request(quality: quality, correctsLanguage: correctsLanguage).perform(on: image, orientation: nil))
    }

    public static func lines(inImageAt url: URL, quality: Quality = .accurate) async throws -> [PdfRecognizedLine] {
        lines(of: try await request(quality: quality).perform(on: url, orientation: nil))
    }

    private static func request(quality: Quality, correctsLanguage: Bool = true) -> RecognizeTextRequest {
        var request = RecognizeTextRequest()
        request.recognitionLevel = quality == .accurate ? .accurate : .fast
        request.automaticallyDetectsLanguage = correctsLanguage
        request.usesLanguageCorrection = correctsLanguage
        return request
    }

    private static func lines(of observations: [RecognizedTextObservation]) -> [PdfRecognizedLine] {
        observations.compactMap { observation in
            guard let candidate = observation.topCandidates(1).first, !candidate.string.isEmpty else { return nil }
            return PdfRecognizedLine(text: candidate.string, rect: observation.boundingBox.cgRect, confidence: candidate.confidence)
        }
    }
}

#endif
