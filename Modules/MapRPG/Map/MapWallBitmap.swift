// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

/// The map picture as the wall search sees it: lightness, a and b of the CIE Lab colour of every pixel, which differ the way
/// the eye sees colours differ. Plain arrays, so the search is pure and testable. Pixels are in the picture's own
/// orientation, rows from the top; `MapWallBitmapSpace` converts between them and the editor's canvas.
struct MapWallBitmap: Sendable, Equatable {
    let width: Int
    let height: Int
    let lightness: [Float]
    let green: [Float]
    let blue: [Float]

    /// A bitmap whose pixel at `(x, y)` is `color(x, y)` (red, green, blue).
    init(width: Int, height: Int, color: (Int, Int) -> (UInt8, UInt8, UInt8)) {
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let (red, green, blue) = color(x, y)
                let index = (y * width + x) * 4
                rgba[index] = red
                rgba[index + 1] = green
                rgba[index + 2] = blue
            }
        }
        self.init(width: width, height: height, rgba: rgba)
    }

    /// - Parameter rgba: four bytes a pixel, rows from the top.
    init(width: Int, height: Int, rgba: [UInt8]) {
        precondition(rgba.count == width * height * 4, "A bitmap needs four bytes per pixel.")
        self.width = width
        self.height = height
        var lightness = [Float](repeating: 0, count: width * height)
        var green = lightness
        var blue = lightness
        for index in 0..<(width * height) {
            let lab = Self.lab(red: rgba[index * 4], green: rgba[index * 4 + 1], blue: rgba[index * 4 + 2])
            lightness[index] = lab.lightness
            green[index] = lab.a
            blue[index] = lab.b
        }
        self.lightness = lightness
        self.green = green
        self.blue = blue
    }

    /// `image` scaled so its longer side has `longSide` pixels.
    /// - Returns: `nil` when the image has no size or cannot be drawn.
    init?(image: CGImage, longSide: Int) {
        guard image.width > 0, image.height > 0, longSide > 0 else { return nil }
        let scale = Double(longSide) / Double(max(image.width, image.height))
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.init(width: width, height: height, rgba: rgba)
    }

    // MARK: - Colour

    private static let linearValues: [Float] = (0..<256).map { value in
        let channel = Float(value) / 255
        return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }

    /// The CIE Lab colour (D65) of an sRGB colour.
    static func lab(red: UInt8, green: UInt8, blue: UInt8) -> (lightness: Float, a: Float, b: Float) {
        let r = linearValues[Int(red)], g = linearValues[Int(green)], b = linearValues[Int(blue)]
        let x = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047
        let y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
        let z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883
        func curve(_ t: Float) -> Float { t > 0.008856 ? cbrt(t) : 7.787 * t + 16.0 / 116.0 }
        let fx = curve(x), fy = curve(y), fz = curve(z)
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }
}

/// Converts points between the editor's canvas, where the walls are stored, and the pixels of a `MapWallBitmap`, which has
/// the picture's own orientation. The canvas shows the picture turned by `degrees` and stretched to the map's size
/// (`MapOrientedImage`).
struct MapWallBitmapSpace: Sendable, Equatable {
    let canvasSize: CGSize
    /// The picture's size in the unit the editor draws it in (`AKImage.fixedSize`).
    let imageSize: CGSize
    let degrees: Double
    let bitmapSize: CGSize

    private var rotatedSize: CGSize {
        ViewportGeometry.rotatedContentSize(imageSize, rotationDegrees: degrees)
    }

    /// Whether the conversions can be made: every size has an area.
    var isValid: Bool {
        canvasSize.isFiniteAndPositive && imageSize.isFiniteAndPositive && bitmapSize.isFiniteAndPositive
            && rotatedSize.isFiniteAndPositive
    }

    func bitmapPoint(fromCanvas point: CGPoint) -> CGPoint {
        let rotated = rotatedSize
        let inRotated = CGPoint(x: point.x * rotated.width / canvasSize.width, y: point.y * rotated.height / canvasSize.height)
        let content = ViewportGeometry.contentPoint(fromRotated: inRotated, contentSize: imageSize, rotationDegrees: degrees)
        return CGPoint(x: content.x * bitmapSize.width / imageSize.width, y: content.y * bitmapSize.height / imageSize.height)
    }

    func canvasPoint(fromBitmap point: CGPoint) -> CGPoint {
        let rotated = rotatedSize
        let content = CGPoint(x: point.x * imageSize.width / bitmapSize.width, y: point.y * imageSize.height / bitmapSize.height)
        let inRotated = ViewportGeometry.rotatedPoint(fromContent: content, contentSize: imageSize, rotationDegrees: degrees)
        return CGPoint(x: inRotated.x * canvasSize.width / rotated.width, y: inRotated.y * canvasSize.height / rotated.height)
    }
}
