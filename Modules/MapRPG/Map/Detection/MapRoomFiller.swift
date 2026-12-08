// @copyright André Trettin

import CoreGraphics
import Foundation

/// The map picture prepared for filling rooms: in color, upright, smoothed so that a grid or the
/// joints between floor tiles are gone. Pixels are interleaved RGB, rows from the top.
struct MapFillPicture: Sendable {
    let width: Int
    let height: Int
    let pixels: [UInt8]
    /// The map's content size; the rooms are in these coordinates.
    let canvasSize: CGSize
}

/// A room found by tapping into it: the area that has about the color of the tapped spot and is
/// not cut off from it by a wall, as a polygon with a few corners (pins).
struct MapFilledRoom: Identifiable, Sendable {
    let id = UUID()
    /// Where the user tapped, in map (content) coordinates.
    let seed: CGPoint
    var polygon: [CGPoint]
    /// The room's share of the picture.
    var share: Double
}

/// Fills a room from a point, like a magic wand: the area grows from the tapped pixel as long as
/// its color stays close to the tapped color and does not jump between neighbouring pixels. A
/// wall, which differs from the floor, stops it. The result is cleaned (specks closed, thin leaks
/// through a crack cut off) and its outer outline traced; holes of furniture and text are ignored.
enum MapRoomFiller {
    /// The most a channel of a pixel may differ from the tapped color, at tolerance 1.
    static let seedTolerance: Float = 50
    /// The most a channel may jump between two neighbouring pixels, at tolerance 1.
    static let stepTolerance: Float = 14
    /// The median that removes lines up to this many pixels thin is of a square of 2 × radius + 1.
    static let medianRadius = 2
    /// A gap up to about twice this wide, in the filled area, is closed: a speck of the picture.
    /// Larger holes (furniture, text) stay holes, which the outline ignores. A wall must stay
    /// wider than this gap, or the rooms on both sides join.
    static let closingRadius = 1
    /// A leak up to about twice this wide, a crack in a wall, is cut off. Anything thinner, such
    /// as the wall itself, is not a room.
    static let openingRadius = 4
    /// An area smaller than this share of the picture is not a room.
    static let minimumShare = 0.0005

    // MARK: - Preparing

    /// - Parameters:
    ///   - degrees: the rotation the map shows its photo with (`MapModel.degrees`).
    ///   - canvasSize: the map's content size.
    @concurrent
    static func prepare(image: CGImage, degrees: Double, canvasSize: CGSize, medianRadius: Int = medianRadius) async -> MapFillPicture? {
        guard let size = MapRoomDetector.analysisSize(for: canvasSize), image.width > 0, image.height > 0 else { return nil }
        var rgba = [UInt8](repeating: 255, count: size.width * size.height * 4)
        let drawn = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: size.width,
                height: size.height,
                bitsPerComponent: 8,
                bytesPerRow: size.width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            return MapRoomDetector.drawMapPicture(image, degrees: degrees, into: context, width: size.width, height: size.height)
        }
        guard drawn else { return nil }
        var rgb = [UInt8](repeating: 0, count: size.width * size.height * 3)
        for index in 0..<size.width * size.height {
            rgb[index * 3] = rgba[index * 4]
            rgb[index * 3 + 1] = rgba[index * 4 + 1]
            rgb[index * 3 + 2] = rgba[index * 4 + 2]
        }
        return prepare(rgb: rgb, width: size.width, height: size.height, canvasSize: canvasSize, medianRadius: medianRadius)
    }

    /// Smooths a picture (interleaved RGB) with a median.
    static func prepare(rgb: [UInt8], width: Int, height: Int, canvasSize: CGSize, medianRadius: Int = medianRadius) -> MapFillPicture? {
        guard width > 0, height > 0, rgb.count == width * height * 3 else { return nil }
        return MapFillPicture(
            width: width,
            height: height,
            pixels: median(rgb, width: width, height: height, radius: medianRadius),
            canvasSize: canvasSize
        )
    }

    /// A median of each channel along the rows, then along the columns (close to a median over
    /// the square, and much faster). It removes lines up to `radius` pixels thin. At the
    /// picture's edge it takes the pixels that exist.
    static func median(_ pixels: [UInt8], width: Int, height: Int, radius: Int) -> [UInt8] {
        let alongRows = median(pixels, width: width, height: height, radius: radius, alongRows: true)
        return median(alongRows, width: width, height: height, radius: radius, alongRows: false)
    }

    private static func median(_ source: [UInt8], width: Int, height: Int, radius: Int, alongRows: Bool) -> [UInt8] {
        var result = source
        let length = alongRows ? width : height
        let lines = alongRows ? height : width
        // The distance, in bytes, between neighbours along a line and between two lines.
        let step = alongRows ? 3 : width * 3
        let lineStep = alongRows ? width * 3 : 3
        withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 2 * radius + 1) { window in
            source.withUnsafeBufferPointer { input in
                result.withUnsafeMutableBufferPointer { output in
                    for line in 0..<lines {
                        for position in 0..<length {
                            let low = max(position - radius, 0)
                            let high = min(position + radius, length - 1)
                            for channel in 0..<3 {
                                let base = line * lineStep + channel
                                var count = 0
                                for neighbour in low...high {
                                    let value = input[base + neighbour * step]
                                    // Insertion sort: the window is small.
                                    var slot = count
                                    while slot > 0, window[slot - 1] > value {
                                        window[slot] = window[slot - 1]
                                        slot -= 1
                                    }
                                    window[slot] = value
                                    count += 1
                                }
                                output[base + position * step] = window[count / 2]
                            }
                        }
                    }
                }
            }
        }
        return result
    }

    // MARK: - Filling

    /// - Parameters:
    ///   - seed: the tapped point in map (content) coordinates.
    ///   - tolerance: scales how far a color may differ; 1 is the default.
    ///   - blocked: pixels the fill may not enter, one per pixel of the picture (rows from the
    ///     top): the walls the user marked. `nil` for none.
    ///   - ignoresColor: only `blocked` limits the fill, not the colors.
    @concurrent
    static func fill(
        in picture: MapFillPicture,
        at seed: CGPoint,
        tolerance: Double,
        blocked: [Bool]? = nil,
        ignoresColor: Bool = false
    ) async -> MapFilledRoom? {
        fillRoom(in: picture, at: seed, tolerance: tolerance, blocked: blocked, ignoresColor: ignoresColor)
    }

    static func fillRoom(
        in picture: MapFillPicture,
        at seed: CGPoint,
        tolerance: Double,
        blocked: [Bool]? = nil,
        ignoresColor: Bool = false
    ) -> MapFilledRoom? {
        let width = picture.width
        let height = picture.height
        guard picture.canvasSize.width > 0, picture.canvasSize.height > 0 else { return nil }
        let scaleX = picture.canvasSize.width / CGFloat(width)
        let scaleY = picture.canvasSize.height / CGFloat(height)
        let seedX = Int((seed.x / scaleX).rounded(.down))
        let seedY = Int((seed.y / scaleY).rounded(.down))
        guard seedX >= 0, seedY >= 0, seedX < width, seedY < height else { return nil }
        if let blocked {
            guard blocked.count == width * height, !blocked[seedY * width + seedX] else { return nil }
        }

        let pixels = picture.pixels
        let seedLimit = seedTolerance * Float(tolerance)
        let stepLimit = stepTolerance * Float(tolerance)

        // The color of the tapped spot: the mean of the pixels around it.
        var reference: [Float] = [0, 0, 0]
        var counted: Float = 0
        for y in max(seedY - 3, 0)...min(seedY + 3, height - 1) {
            for x in max(seedX - 3, 0)...min(seedX + 3, width - 1) {
                for channel in 0..<3 { reference[channel] += Float(pixels[(y * width + x) * 3 + channel]) }
                counted += 1
            }
        }
        for channel in 0..<3 { reference[channel] /= counted }

        func differs(_ index: Int, from other: Int) -> Bool {
            if let blocked, blocked[index] { return true }
            if ignoresColor { return false }
            for channel in 0..<3 {
                let value = Float(pixels[index * 3 + channel])
                if abs(value - reference[channel]) >= seedLimit { return true }
                if abs(value - Float(pixels[other * 3 + channel])) >= stepLimit { return true }
            }
            return false
        }

        var filled = [Bool](repeating: false, count: width * height)
        var stack: [Int32] = [Int32(seedY * width + seedX)]
        filled[seedY * width + seedX] = true
        while let index32 = stack.popLast() {
            let index = Int(index32)
            let x = index % width
            let y = index / width
            if x > 0, !filled[index - 1], !differs(index - 1, from: index) { filled[index - 1] = true; stack.append(Int32(index - 1)) }
            if x < width - 1, !filled[index + 1], !differs(index + 1, from: index) { filled[index + 1] = true; stack.append(Int32(index + 1)) }
            if y > 0, !filled[index - width], !differs(index - width, from: index) { filled[index - width] = true; stack.append(Int32(index - width)) }
            if y < height - 1, !filled[index + width], !differs(index + width, from: index) { filled[index + width] = true; stack.append(Int32(index + width)) }
        }

        // Close the specks, then cut the thin leaks.
        let closed = MapRoomDetector.erode(
            MapRoomDetector.dilate(filled, width: width, height: height, radius: closingRadius),
            width: width,
            height: height,
            radius: closingRadius
        )
        let cleaned = MapRoomDetector.dilate(
            MapRoomDetector.erode(closed, width: width, height: height, radius: openingRadius),
            width: width,
            height: height,
            radius: openingRadius
        )
        let seedIndex = seedY * width + seedX
        guard cleaned[seedIndex] else { return nil }

        // The area of the tapped pixel, as a traced outline.
        let regions = MapRoomDetector.labelRegions(wall: cleaned.map { !$0 }, width: width, height: height)
        let label = regions.labels[seedIndex]
        guard label > 0 else { return nil }
        let stats = regions.stats[Int(label)]
        let share = Double(stats.pixelCount) / Double(width * height)
        guard share >= minimumShare,
              let contour = MapRoomDetector.outerContour(
                  of: label,
                  startX: stats.startX,
                  startY: stats.startY,
                  labels: regions.labels,
                  width: width,
                  height: height
              ) else { return nil }
        let polygon = MapRoomDetector.simplifiedPolygon(contour, longestEdge: CGFloat(max(width, height)))
        guard polygon.count >= 3 else { return nil }
        return MapFilledRoom(
            seed: seed,
            polygon: polygon.map { CGPoint(x: $0.x * scaleX, y: $0.y * scaleY) },
            share: share
        )
    }
}
