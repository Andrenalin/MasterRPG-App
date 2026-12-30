// @copyright André Trettin

import CoreGraphics
import Foundation

/// A drawn map as pixels on the canvas of its map: turned like the map shows it, and no larger than the analysis needs.
/// Row 0 is the top of the canvas.
struct MapPicturePixels: Sendable {
    let width: Int
    let height: Int
    /// Red, green, blue and an unused byte per pixel, row by row.
    let bytes: [UInt8]

    init(width: Int, height: Int, bytes: [UInt8]) {
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    /// - Parameters:
    ///   - image: the upright picture of the map.
    ///   - degrees: how far the map turns it, clockwise.
    ///   - maximumSide: the longer side of the result at most; a smaller picture is not enlarged.
    init?(image: CGImage, degrees: Double, maximumSide: Int) {
        let imageWidth = Double(image.width)
        let imageHeight = Double(image.height)
        guard imageWidth > 0, imageHeight > 0 else { return nil }
        let radians = degrees * .pi / 180
        let turnedWidth = abs(cos(radians)) * imageWidth + abs(sin(radians)) * imageHeight
        let turnedHeight = abs(sin(radians)) * imageWidth + abs(cos(radians)) * imageHeight
        let scale = min(1, Double(maximumSide) / max(turnedWidth, turnedHeight))
        let width = max(2, Int((turnedWidth * scale).rounded()))
        let height = max(2, Int((turnedHeight * scale).rounded()))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { buffer in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                  ) else { return false }
            context.interpolationQuality = .high
            context.translateBy(x: Double(width) / 2, y: Double(height) / 2)
            // The context counts upward, so a clockwise turn on screen is a negative angle here.
            context.rotate(by: -radians)
            context.draw(image, in: CGRect(
                x: -imageWidth * scale / 2, y: -imageHeight * scale / 2, width: imageWidth * scale, height: imageHeight * scale
            ))
            return true
        }
        guard isDrawn else { return nil }
        self.init(width: width, height: height, bytes: bytes)
    }

    /// The picture as a map shows it, turned `degrees` clockwise; the picture itself when it is not turned.
    @concurrent
    static func turned(_ image: CGImage, degrees: Double) async -> CGImage? {
        guard degrees.truncatingRemainder(dividingBy: 360) != 0 else { return image }
        return MapPicturePixels(image: image, degrees: degrees, maximumSide: .max)?.cgImage
    }

    private var cgImage: CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
            decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }
}
