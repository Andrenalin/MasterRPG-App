// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

/// One straight piece of a detected wall or door, in map (content) coordinates.
struct MapDetectedSegment: Equatable, Sendable {
    var start: CGPoint
    var end: CGPoint

    var length: CGFloat {
        start.separation(to: end)
    }

    /// Whether `other` runs along the same line between (about) the same end points, in either
    /// direction. Two rooms that share a wall each detect it.
    func isDuplicate(of other: MapDetectedSegment, tolerance: CGFloat) -> Bool {
        (start.separation(to: other.start) <= tolerance && end.separation(to: other.end) <= tolerance)
            || (start.separation(to: other.end) <= tolerance && end.separation(to: other.start) <= tolerance)
    }

    /// The distance from `point` to the closest point of the segment.
    func distance(from point: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return point.separation(to: start) }
        let t = max(0, min(1, ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared))
        return point.separation(to: CGPoint(x: start.x + t * dx, y: start.y + t * dy))
    }
}

extension CGPoint {
    fileprivate func separation(to other: CGPoint) -> CGFloat {
        hypot(x - other.x, y - other.y)
    }
}

/// A room the detector found: its outline and the walls and doors around it.
struct MapRoomCandidate: Identifiable, Equatable, Sendable {
    let id: UUID
    /// The outline in map (content) coordinates, a few vertices.
    var polygon: [CGPoint]
    /// The outline's edges that are no door.
    var walls: [MapDetectedSegment]
    var doors: [MapDetectedSegment]
    /// The room's area in map (content) units.
    var area: CGFloat
}

/// Everything the detector found on a map, in reading order (top to bottom, left to right).
struct MapRoomAnalysis: Equatable, Sendable {
    static let empty = MapRoomAnalysis(candidates: [])

    /// A candidate that existing rooms cover by at least this share is not suggested again.
    static let coveredShare = 0.5
    private static let samplesPerAxis = 10

    var candidates: [MapRoomCandidate]

    /// The candidates still to suggest: not skipped and not already covered by a room. The cells
    /// of a hex grid cover the whole map and are not rooms.
    func remaining(excluding rooms: [MapEntryModel], skipped: Set<UUID>) -> [MapRoomCandidate] {
        let paths: [(bounds: CGRect, path: CGPath)] = rooms.compactMap { room in
            guard !room.isHexGrid, room.coordinates.count >= 3, let bounds = room.coordinates.bounds else { return nil }
            let path = CGMutablePath()
            path.addLines(between: room.coordinates)
            path.closeSubpath()
            return (bounds, path)
        }
        return candidates.filter { candidate in
            !skipped.contains(candidate.id) && Self.coverage(of: candidate, by: paths) < Self.coveredShare
        }
    }

    /// The share of the candidate's area, sampled on a grid, that the paths cover.
    private static func coverage(of candidate: MapRoomCandidate, by paths: [(bounds: CGRect, path: CGPath)]) -> Double {
        guard !paths.isEmpty, let bounds = candidate.polygon.bounds else { return 0 }
        let outline = CGMutablePath()
        outline.addLines(between: candidate.polygon)
        outline.closeSubpath()
        var inside = 0
        var covered = 0
        for row in 0..<samplesPerAxis {
            for column in 0..<samplesPerAxis {
                let point = CGPoint(
                    x: bounds.minX + bounds.width * (CGFloat(column) + 0.5) / CGFloat(samplesPerAxis),
                    y: bounds.minY + bounds.height * (CGFloat(row) + 0.5) / CGFloat(samplesPerAxis)
                )
                guard outline.contains(point) else { continue }
                inside += 1
                if paths.contains(where: { $0.bounds.contains(point) && $0.path.contains(point) }) {
                    covered += 1
                }
            }
        }
        return inside == 0 ? 0 : Double(covered) / Double(inside)
    }
}

/// A grayscale picture of the map, upright and as wide and high as the map's canvas is
/// proportioned, rows from the top.
struct MapGrayBitmap: Equatable, Sendable {
    let width: Int
    let height: Int
    var pixels: [UInt8]

    init(width: Int, height: Int, fill: UInt8 = 255) {
        self.width = width
        self.height = height
        pixels = [UInt8](repeating: fill, count: max(0, width * height))
    }

    /// Paints the rectangle (clamped to the bitmap).
    mutating func fill(x: Int, y: Int, width rectWidth: Int, height rectHeight: Int, with value: UInt8) {
        let minX = max(0, x), maxX = min(width, x + rectWidth)
        let minY = max(0, y), maxY = min(height, y + rectHeight)
        guard minX < maxX, minY < maxY else { return }
        for row in minY..<maxY {
            for column in minX..<maxX {
                pixels[row * width + column] = value
            }
        }
    }
}

/// Finds the rooms of a map picture: the areas that walls (and doors) close in.
///
/// The picture is reduced to a mask of wall pixels, which is closed so that a doorway no wider
/// than `closingRadiusDivisor` allows becomes wall as well. The connected areas between the
/// walls are the rooms; the area around the dungeon is dropped. The pixels the closing added in
/// a doorway are the doors.
enum MapRoomDetector {
    /// The longest edge, in pixels, of the picture that is analysed.
    static let maximumAnalysisPixels = 1024
    /// Wall lines up to twice this wide (a drawn grid) are not walls.
    static let gridLineRadius = 1
    /// A doorway up to about `2 / closingRadiusDivisor` of the map's short side is closed.
    static let closingRadiusDivisor = 60
    /// An area smaller than this share of the picture is noise (a dot, a label).
    static let minimumRoomShare = 0.003
    /// An area larger than this share means that no walls were found.
    static let maximumRoomShare = 0.7
    /// An area that touches this share of the picture's border is the surroundings of the map.
    static let maximumBorderShare = 0.25
    static let maximumVertices = 24

    // MARK: - Entry points

    /// - Parameters:
    ///   - degrees: the rotation the map shows its photo with (`MapModel.degrees`).
    ///   - canvasSize: the map's content size; the result is in these coordinates.
    @concurrent
    static func analyze(image: CGImage, degrees: Double, canvasSize: CGSize) async -> MapRoomAnalysis {
        guard let bitmap = rasterize(image, degrees: degrees, canvasSize: canvasSize) else { return .empty }
        return analyze(bitmap: bitmap, canvasSize: canvasSize)
    }

    static func analyze(bitmap: MapGrayBitmap, canvasSize: CGSize) -> MapRoomAnalysis {
        guard bitmap.width >= 8, bitmap.height >= 8,
              bitmap.pixels.count == bitmap.width * bitmap.height,
              canvasSize.width.isFinite, canvasSize.height.isFinite,
              canvasSize.width > 0, canvasSize.height > 0 else { return .empty }
        let darkWalls = wallsAreDark(bitmap)
        // The minority of the picture is the walls; if that finds nothing, try the other way.
        for polarity in [darkWalls, !darkWalls] {
            let analysis = analyze(bitmap: bitmap, canvasSize: canvasSize, darkWalls: polarity)
            if !analysis.candidates.isEmpty { return analysis }
        }
        return .empty
    }

    // MARK: - Rasterizing

    /// Draws the photo the way the map canvas shows it (rotated, then stretched to the canvas)
    /// into a grayscale bitmap whose longest edge is `maximumAnalysisPixels`.
    static func rasterize(_ image: CGImage, degrees: Double, canvasSize: CGSize) -> MapGrayBitmap? {
        guard let size = analysisSize(for: canvasSize), image.width > 0, image.height > 0 else { return nil }
        var bitmap = MapGrayBitmap(width: size.width, height: size.height)
        let drawn = bitmap.pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: size.width,
                height: size.height,
                bitsPerComponent: 8,
                bytesPerRow: size.width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            return drawMapPicture(image, degrees: degrees, into: context, width: size.width, height: size.height)
        }
        return drawn ? bitmap : nil
    }

    /// The pixel size of the analysed picture of a map of this size: its longest edge is
    /// `maximumAnalysisPixels`.
    static func analysisSize(for canvasSize: CGSize) -> (width: Int, height: Int)? {
        guard canvasSize.width.isFinite, canvasSize.height.isFinite,
              canvasSize.width > 0, canvasSize.height > 0 else { return nil }
        let factor = CGFloat(maximumAnalysisPixels) / max(canvasSize.width, canvasSize.height)
        return (
            max(1, Int((canvasSize.width * factor).rounded())),
            max(1, Int((canvasSize.height * factor).rounded()))
        )
    }

    /// Fills the context white and draws the photo into it the way the map canvas shows it.
    static func drawMapPicture(_ image: CGImage, degrees: Double, into context: CGContext, width: Int, height: Int) -> Bool {
        let original = CGSize(width: image.width, height: image.height)
        let rotated = ViewportGeometry.rotatedContentSize(original, rotationDegrees: degrees)
        guard rotated.width > 0, rotated.height > 0 else { return false }
        context.interpolationQuality = .high
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Rows from the top, as in the map canvas.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        // The order of `MapOrientedImage`: rotate about the center, then stretch.
        context.scaleBy(x: CGFloat(width) / rotated.width, y: CGFloat(height) / rotated.height)
        context.translateBy(x: rotated.width / 2, y: rotated.height / 2)
        context.rotate(by: CGFloat(ViewportGeometry.normalize(rotationDegrees: degrees)) * .pi / 180)
        // `CGContext.draw` draws an image upright for a bottom-up context.
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(
            x: -original.width / 2,
            y: -original.height / 2,
            width: original.width,
            height: original.height
        ))
        return true
    }

    // MARK: - Analysis

    private static func analyze(bitmap: MapGrayBitmap, canvasSize: CGSize, darkWalls: Bool) -> MapRoomAnalysis {
        let width = bitmap.width
        let height = bitmap.height
        let threshold = otsuThreshold(of: bitmap.pixels)
        let rawWalls = bitmap.pixels.map { darkWalls ? $0 <= threshold : $0 > threshold }

        let base = dilate(erode(rawWalls, width: width, height: height, radius: gridLineRadius), width: width, height: height, radius: gridLineRadius)
        let closingRadius = max(2, min(width, height) / closingRadiusDivisor)
        let closed = erode(dilate(base, width: width, height: height, radius: closingRadius), width: width, height: height, radius: closingRadius)

        let candidates = roomCandidates(
            base: base,
            closed: closed,
            width: width,
            height: height,
            closingRadius: closingRadius,
            canvasSize: canvasSize
        )
        return candidates.isEmpty ? .empty : MapRoomAnalysis(candidates: candidates)
    }

    /// The rooms between the walls: the connected areas of the closed wall mask's complement,
    /// without the surroundings of the map, noise and a picture that is all one area. In reading
    /// order. `base` is the wall mask, `closed` the same with the doorways closed.
    static func roomCandidates(
        base: [Bool],
        closed: [Bool],
        width: Int,
        height: Int,
        closingRadius: Int,
        canvasSize: CGSize
    ) -> [MapRoomCandidate] {
        let rooms = labelRegions(wall: closed, width: width, height: height)
        let totalPixels = width * height
        let perimeter = 2 * (width + height)
        let keptLabels = rooms.stats.indices.filter { label in
            guard label > 0 else { return false }
            let stats = rooms.stats[label]
            let share = Double(stats.pixelCount) / Double(totalPixels)
            return share >= minimumRoomShare
                && share <= maximumRoomShare
                && Double(stats.borderPixels) <= maximumBorderShare * Double(perimeter)
        }
        guard !keptLabels.isEmpty else { return [] }

        let doors = detectDoors(
            base: base,
            closed: closed,
            labels: rooms.labels,
            width: width,
            height: height,
            closingRadius: closingRadius
        )

        let scaleX = canvasSize.width / CGFloat(width)
        let scaleY = canvasSize.height / CGFloat(height)
        let longestEdge = CGFloat(max(width, height))
        var candidates: [MapRoomCandidate] = []
        for label in keptLabels {
            let stats = rooms.stats[label]
            guard let contour = outerContour(
                of: Int32(label),
                startX: stats.startX,
                startY: stats.startY,
                labels: rooms.labels,
                width: width,
                height: height
            ) else { continue }
            let polygon = simplifiedPolygon(contour, longestEdge: longestEdge)
            guard polygon.count >= 3 else { continue }

            let roomDoors = doors.filter { $0.adjacentLabels.contains(Int32(label)) }.map(\.segment)
            let doorDistance = CGFloat(closingRadius) * 1.5
            var wallEdges: [MapDetectedSegment] = []
            for index in polygon.indices {
                let edge = MapDetectedSegment(start: polygon[index], end: polygon[(index + 1) % polygon.count])
                let isDoor = roomDoors.contains {
                    $0.distance(from: edge.start) <= doorDistance && $0.distance(from: edge.end) <= doorDistance
                }
                if !isDoor { wallEdges.append(edge) }
            }

            func contentPoint(_ point: CGPoint) -> CGPoint {
                CGPoint(x: point.x * scaleX, y: point.y * scaleY)
            }
            func contentSegment(_ segment: MapDetectedSegment) -> MapDetectedSegment {
                MapDetectedSegment(start: contentPoint(segment.start), end: contentPoint(segment.end))
            }
            candidates.append(MapRoomCandidate(
                id: UUID(),
                polygon: polygon.map(contentPoint),
                walls: wallEdges.map(contentSegment),
                doors: roomDoors.map(contentSegment),
                area: CGFloat(stats.pixelCount) * scaleX * scaleY
            ))
        }

        // Reading order: rows of a tenth of the map's height, left to right within a row.
        let band = max(canvasSize.height / 10, 1)
        candidates.sort { lhs, rhs in
            let l = lhs.polygon.bounds ?? .zero
            let r = rhs.polygon.bounds ?? .zero
            let lBand = (l.minY / band).rounded(.down)
            let rBand = (r.minY / band).rounded(.down)
            return lBand == rBand ? l.minX < r.minX : lBand < rBand
        }
        return candidates
    }

    /// Whether the walls are the darker part of the picture: the dark pixels are the minority.
    static func wallsAreDark(_ bitmap: MapGrayBitmap) -> Bool {
        let threshold = otsuThreshold(of: bitmap.pixels)
        let dark = bitmap.pixels.reduce(0) { $0 + ($1 <= threshold ? 1 : 0) }
        return dark * 2 <= bitmap.pixels.count
    }

    /// Otsu's threshold: the gray level that separates the two pixel populations best.
    static func otsuThreshold(of pixels: [UInt8]) -> UInt8 {
        var histogram = [Int](repeating: 0, count: 256)
        for pixel in pixels { histogram[Int(pixel)] += 1 }
        let total = pixels.count
        guard total > 0 else { return 127 }
        var sumAll = 0.0
        for level in 0..<256 { sumAll += Double(level * histogram[level]) }
        var backgroundWeight = 0
        var backgroundSum = 0.0
        var bestVariance = -1.0
        var best = 127
        for level in 0..<256 {
            backgroundWeight += histogram[level]
            guard backgroundWeight > 0 else { continue }
            let foregroundWeight = total - backgroundWeight
            guard foregroundWeight > 0 else { break }
            backgroundSum += Double(level * histogram[level])
            let backgroundMean = backgroundSum / Double(backgroundWeight)
            let foregroundMean = (sumAll - backgroundSum) / Double(foregroundWeight)
            let difference = backgroundMean - foregroundMean
            let variance = Double(backgroundWeight) * Double(foregroundWeight) * difference * difference
            if variance > bestVariance {
                bestVariance = variance
                best = level
            }
        }
        return UInt8(best)
    }

    // MARK: - Morphology

    /// A pixel is set when any pixel of the square of the given radius around it is. Pixels
    /// outside the picture count as unset. Two linear passes over prefix sums.
    static func dilate(_ mask: [Bool], width: Int, height: Int, radius: Int) -> [Bool] {
        guard radius > 0 else { return mask }
        var horizontal = [Bool](repeating: false, count: mask.count)
        var prefix = [Int32](repeating: 0, count: max(width, height) + 1)
        for row in 0..<height {
            let offset = row * width
            for column in 0..<width {
                prefix[column + 1] = prefix[column] + (mask[offset + column] ? 1 : 0)
            }
            for column in 0..<width {
                let low = max(column - radius, 0)
                let high = min(column + radius + 1, width)
                horizontal[offset + column] = prefix[high] - prefix[low] > 0
            }
        }
        var result = [Bool](repeating: false, count: mask.count)
        for column in 0..<width {
            for row in 0..<height {
                prefix[row + 1] = prefix[row] + (horizontal[row * width + column] ? 1 : 0)
            }
            for row in 0..<height {
                let low = max(row - radius, 0)
                let high = min(row + radius + 1, height)
                result[row * width + column] = prefix[high] - prefix[low] > 0
            }
        }
        return result
    }

    /// The opposite of `dilate`. Pixels outside the picture count as set, so walls at the
    /// picture's border are not eaten.
    static func erode(_ mask: [Bool], width: Int, height: Int, radius: Int) -> [Bool] {
        guard radius > 0 else { return mask }
        return dilate(mask.map { !$0 }, width: width, height: height, radius: radius).map { !$0 }
    }

    // MARK: - Regions

    struct RegionStats {
        var pixelCount = 0
        var borderPixels = 0
        /// The topmost, then leftmost pixel; where the contour starts.
        var startX = 0
        var startY = 0
    }

    /// Labels the 4-connected areas of non-wall pixels. Label 0 is wall.
    static func labelRegions(
        wall: [Bool],
        width: Int,
        height: Int
    ) -> (labels: [Int32], stats: [RegionStats]) {
        var labels = [Int32](repeating: 0, count: wall.count)
        var stats = [RegionStats()]
        var stack: [Int32] = []
        for start in 0..<wall.count where !wall[start] && labels[start] == 0 {
            let label = Int32(stats.count)
            var region = RegionStats(startX: start % width, startY: start / width)
            labels[start] = label
            stack.append(Int32(start))
            while let index32 = stack.popLast() {
                let index = Int(index32)
                let x = index % width
                let y = index / width
                region.pixelCount += 1
                if x == 0 || y == 0 || x == width - 1 || y == height - 1 { region.borderPixels += 1 }
                if x > 0, !wall[index - 1], labels[index - 1] == 0 { labels[index - 1] = label; stack.append(Int32(index - 1)) }
                if x < width - 1, !wall[index + 1], labels[index + 1] == 0 { labels[index + 1] = label; stack.append(Int32(index + 1)) }
                if y > 0, !wall[index - width], labels[index - width] == 0 { labels[index - width] = label; stack.append(Int32(index - width)) }
                if y < height - 1, !wall[index + width], labels[index + width] == 0 { labels[index + width] = label; stack.append(Int32(index + width)) }
            }
            stats.append(region)
        }
        return (labels, stats)
    }

    // MARK: - Doors

    private struct DetectedDoor {
        var segment: MapDetectedSegment
        var adjacentLabels: Set<Int32>
    }

    /// The pixels the closing added are bridges over gaps in the walls. A bridge that touches two
    /// different areas is a doorway between them. Its segment is in picture pixels.
    private static func detectDoors(
        base: [Bool],
        closed: [Bool],
        labels: [Int32],
        width: Int,
        height: Int,
        closingRadius: Int
    ) -> [DetectedDoor] {
        var bridge = [Bool](repeating: false, count: closed.count)
        for index in closed.indices where closed[index] && !base[index] { bridge[index] = true }

        var visited = [Bool](repeating: false, count: closed.count)
        var doors: [DetectedDoor] = []
        var stack: [Int] = []
        for start in bridge.indices where bridge[start] && !visited[start] {
            var pixels: [Int] = []
            var adjacent = Set<Int32>()
            visited[start] = true
            stack.append(start)
            while let index = stack.popLast() {
                pixels.append(index)
                let x = index % width
                let y = index / width
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] {
                    guard nx >= 0, ny >= 0, nx < width, ny < height else { continue }
                    let neighbor = ny * width + nx
                    if labels[neighbor] > 0 { adjacent.insert(labels[neighbor]) }
                    if bridge[neighbor], !visited[neighbor] {
                        visited[neighbor] = true
                        stack.append(neighbor)
                    }
                }
            }
            guard adjacent.count >= 2,
                  let segment = principalSegment(of: pixels, width: width),
                  segment.length >= CGFloat(closingRadius) else { continue }
            doors.append(DetectedDoor(segment: segment, adjacentLabels: adjacent))
        }
        return doors
    }

    /// The line through the pixels' center along their longest direction, as long as they are.
    private static func principalSegment(of pixels: [Int], width: Int) -> MapDetectedSegment? {
        guard pixels.count >= 2 else { return nil }
        var meanX = 0.0, meanY = 0.0
        for index in pixels {
            meanX += Double(index % width) + 0.5
            meanY += Double(index / width) + 0.5
        }
        meanX /= Double(pixels.count)
        meanY /= Double(pixels.count)
        var xx = 0.0, yy = 0.0, xy = 0.0
        for index in pixels {
            let dx = Double(index % width) + 0.5 - meanX
            let dy = Double(index / width) + 0.5 - meanY
            xx += dx * dx
            yy += dy * dy
            xy += dx * dy
        }
        let angle = 0.5 * atan2(2 * xy, xx - yy)
        let axisX = cos(angle)
        let axisY = sin(angle)
        var low = Double.infinity, high = -Double.infinity
        for index in pixels {
            let dx = Double(index % width) + 0.5 - meanX
            let dy = Double(index / width) + 0.5 - meanY
            let t = dx * axisX + dy * axisY
            low = min(low, t)
            high = max(high, t)
        }
        guard low.isFinite, high.isFinite, high > low else { return nil }
        return MapDetectedSegment(
            start: CGPoint(x: meanX + axisX * low, y: meanY + axisY * low),
            end: CGPoint(x: meanX + axisX * high, y: meanY + axisY * high)
        )
    }

    // MARK: - Contour

    /// The outer boundary of a labelled area along the pixel edges, as the corners where it
    /// turns, in picture pixels. The area stays on the right of the walk. Holes are ignored.
    static func outerContour(
        of label: Int32,
        startX: Int,
        startY: Int,
        labels: [Int32],
        width: Int,
        height: Int
    ) -> [CGPoint]? {
        func isInside(_ x: Int, _ y: Int) -> Bool {
            x >= 0 && y >= 0 && x < width && y < height && labels[y * width + x] == label
        }
        // Headings: 0 east, 1 south, 2 west, 3 north.
        let stepX = [1, 0, -1, 0]
        let stepY = [0, 1, 0, -1]
        var x = startX
        var y = startY
        var heading = 0
        var corners: [CGPoint] = []
        var steps = 0
        let maximumSteps = 4 * (width + 1) * (height + 1)
        while steps < maximumSteps {
            // The two pixels ahead of the vertex, left and right of the walk.
            let ahead: (left: (Int, Int), right: (Int, Int))
            switch heading {
            case 0: ahead = ((x, y - 1), (x, y))
            case 1: ahead = ((x, y), (x - 1, y))
            case 2: ahead = ((x - 1, y), (x - 1, y - 1))
            default: ahead = ((x - 1, y - 1), (x, y - 1))
            }
            let next: Int
            if isInside(ahead.left.0, ahead.left.1) {
                next = (heading + 3) % 4
            } else if isInside(ahead.right.0, ahead.right.1) {
                next = heading
            } else {
                next = (heading + 1) % 4
            }
            if steps > 0, x == startX, y == startY, next == 0 {
                if heading != next { corners.append(CGPoint(x: x, y: y)) }
                return corners
            }
            if next != heading { corners.append(CGPoint(x: x, y: y)) }
            heading = next
            x += stepX[heading]
            y += stepY[heading]
            steps += 1
        }
        return nil
    }

    /// Reduces the stair-stepped contour to at most `maximumVertices` corners.
    static func simplifiedPolygon(_ contour: [CGPoint], longestEdge: CGFloat) -> [CGPoint] {
        var tolerance = max(1.5, longestEdge * 0.003)
        var polygon = MapPencilStroke.simplifiedClosed(contour, tolerance: tolerance)
        var attempts = 0
        while polygon.count > maximumVertices, attempts < 12 {
            tolerance *= 1.5
            polygon = MapPencilStroke.simplifiedClosed(contour, tolerance: tolerance)
            attempts += 1
        }
        return polygon
    }
}
