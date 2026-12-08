// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import Foundation

/// A map's coordinates on a coarse grid, to compare room outlines by the area they cover.
struct MapRoomGrid: Sendable {
    static let longEdge = 256

    let width: Int
    let height: Int
    let scale: CGFloat

    init(canvasSize: CGSize) {
        scale = CGFloat(Self.longEdge) / max(canvasSize.width, canvasSize.height)
        width = max(1, Int((canvasSize.width * scale).rounded(.up)))
        height = max(1, Int((canvasSize.height * scale).rounded(.up)))
    }

    /// The cells (rows from the top) a polygon covers.
    func mask(of polygon: [CGPoint]) -> MapRoomMask {
        var cells = [UInt8](repeating: 0, count: width * height)
        guard polygon.count >= 3 else { return MapRoomMask(width: width, height: height, cells: cells) }
        cells.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: scale, y: -scale)
            context.setFillColor(gray: 1, alpha: 1)
            context.addLines(between: polygon)
            context.closePath()
            context.fillPath()
        }
        return MapRoomMask(width: width, height: height, cells: cells.map { $0 > 127 ? 1 : 0 })
    }
}

/// The cells one room covers.
struct MapRoomMask: Sendable {
    let width: Int
    let height: Int
    /// 1 where the room is, rows from the top.
    let cells: [UInt8]
    /// The number of cells the room covers.
    let area: Int
    /// The columns and rows the room spans, to skip rooms far apart quickly.
    let bounds: (minX: Int, minY: Int, maxX: Int, maxY: Int)?

    init(width: Int, height: Int, cells: [UInt8]) {
        self.width = width
        self.height = height
        self.cells = cells
        var area = 0
        var bounds: (minX: Int, minY: Int, maxX: Int, maxY: Int)?
        for y in 0..<height {
            for x in 0..<width where cells[y * width + x] != 0 {
                area += 1
                if let current = bounds {
                    bounds = (min(current.minX, x), min(current.minY, y), max(current.maxX, x), max(current.maxY, y))
                } else {
                    bounds = (x, y, x, y)
                }
            }
        }
        self.area = area
        self.bounds = bounds
    }

    /// Intersection over union, 0 when they do not touch.
    func intersectionOverUnion(with other: MapRoomMask) -> Double {
        guard width == other.width, height == other.height else { return 0 }
        guard let a = bounds, let b = other.bounds else { return 0 }
        let minX = max(a.minX, b.minX), maxX = min(a.maxX, b.maxX)
        let minY = max(a.minY, b.minY), maxY = min(a.maxY, b.maxY)
        guard minX <= maxX, minY <= maxY else { return 0 }
        var intersection = 0
        for y in minY...maxY {
            for x in minX...maxX where cells[y * width + x] != 0 && other.cells[y * width + x] != 0 {
                intersection += 1
            }
        }
        let union = area + other.area - intersection
        return union > 0 ? Double(intersection) / Double(union) : 0
    }

    /// The cell farthest from the room's edge, as a point in map (content) coordinates: where a
    /// user would tap to select the room. `nil` for an empty room.
    func deepestPoint(scale: CGFloat) -> CGPoint? {
        // Chamfer distance to the nearest cell outside the room (the picture's edge counts).
        let unreachable = Int32.max / 2
        var distance = cells.map { $0 != 0 ? unreachable : 0 }
        for y in 0..<height {
            for x in 0..<width where distance[y * width + x] != 0 {
                var best = distance[y * width + x]
                best = min(best, (x > 0 ? distance[y * width + x - 1] : 0) + 1)
                best = min(best, (y > 0 ? distance[(y - 1) * width + x] : 0) + 1)
                distance[y * width + x] = best
            }
        }
        for y in stride(from: height - 1, through: 0, by: -1) {
            for x in stride(from: width - 1, through: 0, by: -1) where distance[y * width + x] != 0 {
                var best = distance[y * width + x]
                best = min(best, (x < width - 1 ? distance[y * width + x + 1] : 0) + 1)
                best = min(best, (y < height - 1 ? distance[(y + 1) * width + x] : 0) + 1)
                distance[y * width + x] = best
            }
        }
        guard let deepest = distance.indices.max(by: { distance[$0] < distance[$1] }), distance[deepest] > 0 else { return nil }
        return CGPoint(
            x: (CGFloat(deepest % width) + 0.5) / scale,
            y: (CGFloat(deepest / width) + 0.5) / scale
        )
    }
}

/// How well detected rooms match the expected ones on one map.
struct MapRoomScore: Sendable {
    /// A detected room counts as the expected one when they overlap at least this much.
    static let matchThreshold = 0.5

    let expectedCount: Int
    let detectedCount: Int
    /// The best overlap each expected room got from a detected room that no other expected room
    /// took first; 0 for a room nobody found. In the order of the expected rooms.
    let overlaps: [Double]
    /// The corners (pins) of the detected rooms.
    let detectedVertexCount: Int
    /// The share of the area of all expected rooms that some detected room covers, however the
    /// rooms are cut up. The rooms the user drew are generous (walls included), so this is more
    /// forgiving than a match per room.
    let areaRecall: Double
    /// The share of the area of all detected rooms that lies inside an expected room.
    let areaPrecision: Double

    /// A looser threshold for "roughly this room", since the expected outlines are hand drawn.
    static let looseMatchThreshold = 0.3

    var foundCount: Int { overlaps.filter { $0 >= Self.matchThreshold }.count }
    var looseFoundCount: Int { overlaps.filter { $0 >= Self.looseMatchThreshold }.count }
    /// The share of the expected rooms found.
    var recall: Double { expectedCount > 0 ? Double(foundCount) / Double(expectedCount) : 0 }
    var looseRecall: Double { expectedCount > 0 ? Double(looseFoundCount) / Double(expectedCount) : 0 }
    /// The share of the detected rooms that are an expected room; only meaningful for a detector
    /// that finds rooms by itself.
    var precision: Double { detectedCount > 0 ? Double(foundCount) / Double(detectedCount) : 0 }
    var meanOverlap: Double { overlaps.isEmpty ? 0 : overlaps.reduce(0, +) / Double(overlaps.count) }
    var pinsPerRoom: Double { detectedCount > 0 ? Double(detectedVertexCount) / Double(detectedCount) : 0 }

    static func score(expected: [[CGPoint]], detected: [[CGPoint]], canvasSize: CGSize) -> MapRoomScore {
        let grid = MapRoomGrid(canvasSize: canvasSize)
        let expectedMasks = expected.map { grid.mask(of: $0) }
        let detectedMasks = detected.map { grid.mask(of: $0) }

        var pairs: [(expected: Int, detected: Int, overlap: Double)] = []
        for (expectedIndex, expectedMask) in expectedMasks.enumerated() {
            for (detectedIndex, detectedMask) in detectedMasks.enumerated() {
                let overlap = expectedMask.intersectionOverUnion(with: detectedMask)
                if overlap > 0 { pairs.append((expectedIndex, detectedIndex, overlap)) }
            }
        }
        // Greedy one to one: the best pair first.
        var overlaps = [Double](repeating: 0, count: expected.count)
        var takenExpected = Set<Int>()
        var takenDetected = Set<Int>()
        for pair in pairs.sorted(by: { $0.overlap > $1.overlap }) {
            guard !takenExpected.contains(pair.expected), !takenDetected.contains(pair.detected) else { continue }
            takenExpected.insert(pair.expected)
            takenDetected.insert(pair.detected)
            overlaps[pair.expected] = pair.overlap
        }

        // The area of the union of the expected rooms and of the detected rooms, and what they share.
        var expectedArea = 0, detectedArea = 0, sharedArea = 0
        for index in 0..<(grid.width * grid.height) {
            let isExpected = expectedMasks.contains { $0.cells[index] != 0 }
            let isDetected = detectedMasks.contains { $0.cells[index] != 0 }
            if isExpected { expectedArea += 1 }
            if isDetected { detectedArea += 1 }
            if isExpected && isDetected { sharedArea += 1 }
        }
        return MapRoomScore(
            expectedCount: expected.count,
            detectedCount: detected.count,
            overlaps: overlaps,
            detectedVertexCount: detected.reduce(0) { $0 + $1.count },
            areaRecall: expectedArea > 0 ? Double(sharedArea) / Double(expectedArea) : 0,
            areaPrecision: detectedArea > 0 ? Double(sharedArea) / Double(detectedArea) : 0
        )
    }
}
#endif
