// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import GeneratorRPG

/// Turns what the AI wall finder says about a map picture into the walls the map shows.
enum MapWallAIDetector {
    /// A wall is drawn this thick: 1/`thicknessDivisor` of the map's long edge.
    static let thicknessDivisor = 250

    /// The map picture the way the canvas shows it (rotated, stretched to the canvas), in color,
    /// with its longest edge at most `maximumPixelSize`: what the model looks at, so its
    /// coordinates are fractions of the canvas.
    @concurrent
    static func picture(image: CGImage, degrees: Double, canvasSize: CGSize, maximumPixelSize: Int) async -> CGImage? {
        guard canvasSize.width.isFinite, canvasSize.height.isFinite, canvasSize.width > 0, canvasSize.height > 0 else { return nil }
        let factor = CGFloat(maximumPixelSize) / max(canvasSize.width, canvasSize.height)
        let width = max(1, Int((canvasSize.width * factor).rounded()))
        let height = max(1, Int((canvasSize.height * factor).rounded()))
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), MapRoomDetector.drawMapPicture(image, degrees: degrees, into: context, width: width, height: height) else {
            return nil
        }
        return context.makeImage()
    }

    /// The segments as thin rectangles in map (content) coordinates, with the overlay that shows
    /// them. It carries no mask: the AI answers in segments, not in pixels.
    static func detection(for segments: [MapWallSegment], canvasSize: CGSize) -> MapWallDetection {
        let thickness = max(2, max(canvasSize.width, canvasSize.height) / CGFloat(thicknessDivisor))
        let polygons = segments.compactMap { polygon(for: $0, canvasSize: canvasSize, thickness: thickness) }
        guard !polygons.isEmpty, let size = MapRoomDetector.analysisSize(for: canvasSize) else { return .empty }
        return MapWallDetection(
            width: size.width,
            height: size.height,
            mask: [],
            overlay: MapWallExtractor.overlayImage(for: polygons, canvasSize: canvasSize, width: size.width, height: size.height),
            rooms: [],
            polygons: polygons
        )
    }

    /// The rectangle around the segment, `thickness` wide, its ends square.
    static func polygon(for segment: MapWallSegment, canvasSize: CGSize, thickness: CGFloat) -> [CGPoint]? {
        let start = CGPoint(x: segment.start.x * canvasSize.width, y: segment.start.y * canvasSize.height)
        let end = CGPoint(x: segment.end.x * canvasSize.width, y: segment.end.y * canvasSize.height)
        let length = hypot(end.x - start.x, end.y - start.y)
        guard length > 0 else { return nil }
        let half = thickness / 2
        let normal = CGPoint(x: -(end.y - start.y) / length * half, y: (end.x - start.x) / length * half)
        return [
            CGPoint(x: start.x + normal.x, y: start.y + normal.y),
            CGPoint(x: end.x + normal.x, y: end.y + normal.y),
            CGPoint(x: end.x - normal.x, y: end.y - normal.y),
            CGPoint(x: start.x - normal.x, y: start.y - normal.y)
        ]
    }
}

#endif
