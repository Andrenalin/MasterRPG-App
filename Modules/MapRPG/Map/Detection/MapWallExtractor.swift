// @copyright André Trettin

import CoreGraphics
import Foundation

/// Finds all walls of a map picture as simple polygons.
///
/// It starts from the outlines of the picture, closed to thin bands (`MapRoomDetector.outlineBands`).
/// The lines of the map's grid are removed, parts that are too fat to be a wall (a dark void, a lit
/// patch of floor) are cut away, small leftovers are dropped, and the rest is cut into rectangles
/// by `MapWallVectorizer`. A wall is found along its outlines, so a thick wall gives a polygon on
/// each side.
enum MapWallExtractor {
    /// What the stages keep and cut.
    struct Settings: Sendable {
        /// The closing that merges the two outlines of a wall into one band has the radius of this
        /// fraction of the picture's long edge (1/`bodyRadiusDivisor`); 0 for no closing.
        var bodyRadiusDivisor = 128
        /// A part of the mask that holds a square of this radius, 1/`fatRadiusDivisor` of the long
        /// edge, is too fat to be a wall.
        var fatRadiusDivisor = 40
        /// A connected piece smaller than this share of the picture is not a wall.
        var minimumShare = 0.004
        var removesGrid = true
        var pieces = MapWallVectorizer.Settings.standard

        static let standard = Settings()
    }

    /// A row or column of the picture that is at least this share wall, in a stripe no thicker than
    /// 1/`gridLineDivisor` of the long edge and with hardly any wall next to it, is a line of the
    /// map's grid, which runs all the way across.
    static let gridMinimumShare = 0.25
    /// The thickest grid line, 1/170 of the long edge (6 pixels at the analysis size).
    static let gridLineDivisor = 170

    /// The overlay color, premultiplied RGBA.
    private static let wallColor: [UInt8] = [153, 35, 29, 153]

    /// - Parameters:
    ///   - degrees: the rotation the map shows its photo with (`MapModel.degrees`).
    ///   - canvasSize: the map's content size; the polygons are in these coordinates.
    @concurrent
    static func extract(image: CGImage, degrees: Double, canvasSize: CGSize, settings: Settings = .standard) async -> MapWallDetection {
        guard let bitmap = MapRoomDetector.rasterize(image, degrees: degrees, canvasSize: canvasSize) else { return .empty }
        return extract(bitmap: bitmap, canvasSize: canvasSize, settings: settings)
    }

    /// - Parameter canvasSize: the size of the coordinates of the polygons; the bitmap's size if `nil`.
    static func extract(bitmap: MapGrayBitmap, canvasSize: CGSize? = nil, settings: Settings = .standard) -> MapWallDetection {
        guard let bands = MapRoomDetector.outlineBands(bitmap: bitmap) else { return .empty }
        let width = bitmap.width
        let height = bitmap.height
        let canvas = canvasSize ?? CGSize(width: width, height: height)
        let walls = wallBodies(from: bands, width: width, height: height, settings: settings)
        guard walls.contains(true) else { return .empty }

        let polygons = MapWallVectorizer.polygons(of: walls, width: width, height: height, canvasSize: canvas, settings: settings.pieces)
        guard !polygons.isEmpty else { return .empty }
        return MapWallDetection(
            width: width,
            height: height,
            mask: walls.map { $0 ? MapWallDetection.wall : MapWallDetection.free },
            overlay: overlayImage(for: polygons, canvasSize: canvas, width: width, height: height),
            rooms: [],
            polygons: polygons
        )
    }

    /// The bands without the lines of a grid, without the parts that are too fat, and without the
    /// small pieces.
    static func wallBodies(from bands: [Bool], width: Int, height: Int, settings: Settings = .standard) -> [Bool] {
        let longEdge = max(width, height)
        var closed = settings.removesGrid ? withoutGridLines(bands, width: width, height: height) : bands
        if settings.bodyRadiusDivisor > 0 {
            let bodyRadius = max(2, longEdge / settings.bodyRadiusDivisor)
            closed = MapRoomDetector.erode(
                MapRoomDetector.dilate(closed, width: width, height: height, radius: bodyRadius),
                width: width,
                height: height,
                radius: bodyRadius
            )
        }

        let fatRadius = max(4, longEdge / settings.fatRadiusDivisor)
        let fat = MapRoomDetector.dilate(
            MapRoomDetector.dilate(
                MapRoomDetector.erode(closed, width: width, height: height, radius: fatRadius),
                width: width,
                height: height,
                radius: fatRadius
            ),
            width: width,
            height: height,
            radius: 1
        )
        var thin = closed
        for index in thin.indices where fat[index] { thin[index] = false }
        return MapRoomDetector.keepingLargeStructures(thin, width: width, height: height, minimumShare: settings.minimumShare)
    }

    /// The mask without the rows and columns that are a line of the map's grid. A grid line is a
    /// thin stripe that is mostly wall across the picture with almost none on both sides of it; a
    /// wall is thicker, so a thick stripe stays.
    static func withoutGridLines(_ mask: [Bool], width: Int, height: Int) -> [Bool] {
        var rowShares = [Double](repeating: 0, count: height)
        var columnShares = [Double](repeating: 0, count: width)
        for y in 0..<height {
            for x in 0..<width where mask[y * width + x] {
                rowShares[y] += 1
                columnShares[x] += 1
            }
        }
        rowShares = rowShares.map { $0 / Double(width) }
        columnShares = columnShares.map { $0 / Double(height) }

        let maximumThickness = max(3, max(width, height) / gridLineDivisor)
        let rows = gridLines(in: rowShares, maximumThickness: maximumThickness)
        let columns = gridLines(in: columnShares, maximumThickness: maximumThickness)
        guard rows.contains(true) || columns.contains(true) else { return mask }
        var result = mask
        for y in 0..<height {
            for x in 0..<width where rows[y] || columns[x] { result[y * width + x] = false }
        }
        return result
    }

    /// The rows (or columns) of a grid line, given the share of each that is wall.
    private static func gridLines(in shares: [Double], maximumThickness: Int) -> [Bool] {
        var lines = [Bool](repeating: false, count: shares.count)
        var start = 0
        while start < shares.count {
            guard shares[start] >= gridMinimumShare else {
                start += 1
                continue
            }
            var end = start
            while end < shares.count, shares[end] >= gridMinimumShare { end += 1 }
            let peak = shares[start..<end].min() ?? 0
            let before = shares[max(start - 2, 0)]
            let after = shares[min(end + 1, shares.count - 1)]
            if end - start <= maximumThickness, before <= peak / 2, after <= peak / 2 {
                for index in start..<end { lines[index] = true }
            }
            start = end
        }
        return lines
    }

    /// The polygons filled in the wall color, on a picture of the analysed size, transparent
    /// elsewhere: what saving them puts on the map.
    private static func overlayImage(for polygons: [[CGPoint]], canvasSize: CGSize, width: Int, height: Int) -> CGImage? {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.setShouldAntialias(false)
            // Rows from the top, like the map.
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            let scaleX = CGFloat(width) / canvasSize.width
            let scaleY = CGFloat(height) / canvasSize.height
            for polygon in polygons {
                context.addLines(between: polygon.map { CGPoint(x: $0.x * scaleX, y: $0.y * scaleY) })
                context.closePath()
            }
            context.fillPath()
            return true
        }
        guard drawn else { return nil }
        for index in 0..<width * height where pixels[index * 4 + 3] != 0 {
            pixels.replaceSubrange(index * 4..<index * 4 + 4, with: wallColor)
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}
