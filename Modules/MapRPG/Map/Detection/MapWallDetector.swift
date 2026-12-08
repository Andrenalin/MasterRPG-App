// @copyright André Trettin

import CoreGraphics
import Foundation

/// The walls found on a map picture, as a mask the size of the analysed bitmap and as a
/// translucent overlay of the same size to lay over the map.
struct MapWallDetection: Sendable {
    static let empty = MapWallDetection(width: 0, height: 0, mask: [], overlay: nil, rooms: [])

    /// What a mask pixel holds.
    static let free: UInt8 = 0
    static let wall: UInt8 = 1
    /// A door the user marked: it closes an opening like a wall, but is shown in its own color.
    static let door: UInt8 = 2

    let width: Int
    let height: Int
    /// `free`, `wall` or `door` per pixel, rows from the top.
    let mask: [UInt8]
    /// The walls in red, transparent elsewhere; `nil` without walls.
    let overlay: CGImage?
    /// The rooms between the walls, in map (content) coordinates; doorways up to a small width
    /// count as closed. Only shown, never added to the map.
    let rooms: [MapRoomCandidate]
    /// The walls as simple polygons (no holes), each a closed ring without its first point
    /// repeated, in map (content) coordinates. Only the wall extraction fills them.
    var polygons: [[CGPoint]] = []

    /// The pixels that are a wall or a door.
    var wallPixelCount: Int { mask.reduce(0) { $0 + ($1 != Self.free ? 1 : 0) } }
    var isEmpty: Bool { wallPixelCount == 0 }
}

/// Finds the walls of a map picture, without looking for rooms.
///
/// A wall is not told from the floor by its brightness: on a rendered battle map the stone walls,
/// the floors and the surroundings are all about equally bright. What every wall has is an
/// outline, a line that is darker (or on a dark drawing: lighter) than its surroundings. So the
/// detector marks the pixels that differ from the blurred picture around them by more than the
/// picture's own contrast, closes the outlines into solid bands, and keeps only the large
/// connected structures: the wall network. Furniture, a grid and the texture of the ground do not
/// connect to anything that large.
extension MapRoomDetector {
    /// The blur that gives the surroundings of a pixel: a box of this fraction of the picture's
    /// long edge, radius 1/200 (5 pixels at the analysis size), applied three times.
    static let localContrastRadiusDivisor = 200
    /// How far a pixel must differ from its surroundings, in units of the picture's own contrast
    /// (root mean square of all differences).
    static let contrastFactor: Float = 1.0
    /// Differences below this (of 255) are never an outline, so a flat picture has no walls.
    static let minimumContrast: Float = 10
    /// The closing that turns the two outlines of a wall into one band: radius 1/512 of the long
    /// edge (2 pixels at the analysis size).
    static let wallFillRadiusDivisor = 512
    /// A connected structure smaller than this share of the picture is not a wall.
    static let minimumWallShare = 0.008
    /// Before the rooms are looked for, a gap in the walls up to about `2 / roomClosingRadiusDivisor`
    /// of the picture's short side (a doorway) is closed.
    static let roomClosingRadiusDivisor = 40

    /// The overlay color, premultiplied RGBA.
    private static let wallColor: [UInt8] = [153, 35, 29, 153]
    private static let doorColor: [UInt8] = [22, 82, 153, 153]

    /// - Parameters:
    ///   - degrees: the rotation the map shows its photo with (`MapModel.degrees`).
    ///   - canvasSize: the map's content size; the result lies over a canvas of this size.
    @concurrent
    static func detectWalls(image: CGImage, degrees: Double, canvasSize: CGSize) async -> MapWallDetection {
        guard let bitmap = rasterize(image, degrees: degrees, canvasSize: canvasSize) else { return .empty }
        return detectWalls(bitmap: bitmap, canvasSize: canvasSize)
    }

    /// - Parameter canvasSize: the size of the coordinates of the rooms; the bitmap's size if `nil`.
    static func detectWalls(bitmap: MapGrayBitmap, canvasSize: CGSize? = nil) -> MapWallDetection {
        guard let mask = wallMask(bitmap: bitmap) else { return .empty }
        return detection(mask: mask, width: bitmap.width, height: bitmap.height, canvasSize: canvasSize)
    }

    /// The wall network of a picture as a mask (`wall` or `free` per pixel, rows from the top), or
    /// `nil` when the picture has none. The outlines of the walls are closed to bands and only the
    /// large connected structures are kept.
    static func wallMask(bitmap: MapGrayBitmap) -> [UInt8]? {
        guard let bands = outlineBands(bitmap: bitmap) else { return nil }
        let kept = keepingLargeStructures(bands, width: bitmap.width, height: bitmap.height, minimumShare: minimumWallShare)
        return kept.contains(true) ? kept.map { $0 ? MapWallDetection.wall : MapWallDetection.free } : nil
    }

    /// The connected structures of `mask` that cover at least `minimumShare` of the picture.
    static func keepingLargeStructures(_ mask: [Bool], width: Int, height: Int, minimumShare: Double) -> [Bool] {
        // Labels the structures: the pixels that are not set are the "wall" of this labeling.
        let (labels, stats) = labelRegions(wall: mask.map { !$0 }, width: width, height: height)
        let minimumPixels = Int(minimumShare * Double(width * height))
        var kept = [Bool](repeating: false, count: mask.count)
        for index in kept.indices where labels[index] > 0 && stats[Int(labels[index])].pixelCount >= minimumPixels {
            kept[index] = true
        }
        return kept
    }

    /// The outlines of a picture (the pixels that differ from their surroundings by more than the
    /// picture's own contrast) closed to bands, before any small structure is dropped; `nil` for
    /// a picture that is too small.
    static func outlineBands(bitmap: MapGrayBitmap) -> [Bool]? {
        let width = bitmap.width
        let height = bitmap.height
        guard width >= 8, height >= 8, bitmap.pixels.count == width * height else { return nil }

        let longEdge = max(width, height)
        let surroundings = blurred(
            bitmap.pixels,
            width: width,
            height: height,
            radius: max(2, longEdge / localContrastRadiusDivisor)
        )
        // Positive where a pixel is darker than its surroundings.
        var contrast = [Float](repeating: 0, count: bitmap.pixels.count)
        var squares: Float = 0
        var cubes: Float = 0
        for index in contrast.indices {
            let difference = surroundings[index] - Float(bitmap.pixels[index])
            contrast[index] = difference
            squares += difference * difference
            cubes += difference * difference * difference
        }
        // Thin lines on a plain ground make a long tail on the side the lines are on: dark
        // outlines a positive skew, light ones a negative skew.
        let sign: Float = cubes >= 0 ? 1 : -1
        let spread = (squares / Float(contrast.count)).squareRoot()
        let threshold = max(minimumContrast, contrastFactor * spread)
        let outlines = contrast.map { sign * $0 > threshold }

        let fillRadius = max(1, longEdge / wallFillRadiusDivisor)
        return erode(
            dilate(outlines, width: width, height: height, radius: fillRadius),
            width: width,
            height: height,
            radius: fillRadius
        )
    }

    /// The walls as a result: the rooms between them and the overlay. A door counts as a wall for
    /// the rooms.
    /// - Parameter canvasSize: the size of the coordinates of the rooms; the mask's size if `nil`.
    static func detection(mask: [UInt8], width: Int, height: Int, canvasSize: CGSize? = nil) -> MapWallDetection {
        let walls = mask.map { $0 != MapWallDetection.free }
        let sealed = sealedWalls(walls, width: width, height: height)
        let rooms = roomCandidates(
            base: walls,
            closed: sealed,
            width: width,
            height: height,
            closingRadius: roomClosingRadius(width: width, height: height),
            canvasSize: canvasSize ?? CGSize(width: width, height: height)
        )
        return MapWallDetection(
            width: width,
            height: height,
            mask: mask,
            overlay: overlayImage(for: mask, width: width, height: height),
            rooms: rooms
        )
    }

    /// The radius that closes a doorway: about `2 / roomClosingRadiusDivisor` of the picture's
    /// short side is the widest gap it closes.
    static func roomClosingRadius(width: Int, height: Int) -> Int {
        max(2, min(width, height) / roomClosingRadiusDivisor)
    }

    /// The walls with the gaps of a doorway closed: what separates one room from the next.
    static func sealedWalls(_ walls: [Bool], width: Int, height: Int) -> [Bool] {
        let radius = roomClosingRadius(width: width, height: height)
        return erode(
            dilate(walls, width: width, height: height, radius: radius),
            width: width,
            height: height,
            radius: radius
        )
    }

    // MARK: - Blur

    /// A box blur of the given radius, repeated three times (close to a Gaussian). At the
    /// picture's edge only the pixels that exist are averaged.
    static func blurred(_ pixels: [UInt8], width: Int, height: Int, radius: Int) -> [Float] {
        var values = pixels.map { Float($0) }
        var scratch = [Float](repeating: 0, count: values.count)
        var prefix = [Float](repeating: 0, count: max(width, height) + 1)
        for _ in 0..<3 {
            for row in 0..<height {
                let offset = row * width
                for column in 0..<width {
                    prefix[column + 1] = prefix[column] + values[offset + column]
                }
                for column in 0..<width {
                    let low = max(column - radius, 0)
                    let high = min(column + radius + 1, width)
                    scratch[offset + column] = (prefix[high] - prefix[low]) / Float(high - low)
                }
            }
            for column in 0..<width {
                for row in 0..<height {
                    prefix[row + 1] = prefix[row] + scratch[row * width + column]
                }
                for row in 0..<height {
                    let low = max(row - radius, 0)
                    let high = min(row + radius + 1, height)
                    values[row * width + column] = (prefix[high] - prefix[low]) / Float(high - low)
                }
            }
        }
        return values
    }

    // MARK: - Overlay

    private static func overlayImage(for mask: [UInt8], width: Int, height: Int) -> CGImage? {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for index in mask.indices where mask[index] != MapWallDetection.free {
            pixels.replaceSubrange(index * 4..<index * 4 + 4, with: mask[index] == MapWallDetection.door ? doorColor : wallColor)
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
