// @copyright André Trettin

import CoreGraphics
import Foundation

/// The relief of a landscape map: a grid of heights over the whole canvas, and what stands on the ground. The 3D table raises
/// the map picture to these heights; the 2D map shows the picture only, which has the relief painted into it.
///
/// Every position is a fraction of the canvas (0...1), so the terrain keeps its place when the picture is resized.
public struct MapTerrain: Codable, Equatable, Hashable, Sendable {
    /// The most samples along one side. A stored grid beyond it is not read.
    public static let maximumSamplesPerSide = 512
    public static let maximumScenery = 1_500

    public var columns: Int
    public var rows: Int
    /// One byte per sample, row by row from the top: 0 is the lowest ground, 255 the highest.
    public var heights: Data
    /// How high the highest ground stands, as a fraction of the longer side of the canvas.
    public var relief: Double
    /// The trees, rocks and houses standing on the ground.
    public var scenery: [MapTerrainScenery]
    /// How far the colours of the solids are washed out toward paper (0...1), to go with a drawn picture.
    public var sceneryWash: Double

    public init(columns: Int, rows: Int, heights: Data, relief: Double, scenery: [MapTerrainScenery] = [], sceneryWash: Double = 0) {
        self.columns = columns
        self.rows = rows
        self.heights = heights
        self.relief = relief
        self.scenery = scenery
        self.sceneryWash = sceneryWash
    }

    /// Whether the grid can be read: a decoded one may claim any size.
    public var isValid: Bool {
        columns >= 2 && rows >= 2
            && columns <= Self.maximumSamplesPerSide && rows <= Self.maximumSamplesPerSide
            && heights.count == columns * rows
            && relief.isFinite && relief >= 0 && relief <= 1
    }

    /// The height at a spot given as fractions of the canvas, between 0 (lowest) and 1 (highest), read between the samples
    /// around it. A spot outside the canvas takes the height of its edge.
    public func level(x: Double, y: Double) -> Double {
        guard isValid, x.isFinite, y.isFinite else { return 0 }
        let column = min(max(x, 0), 1) * Double(columns - 1)
        let row = min(max(y, 0), 1) * Double(rows - 1)
        let left = min(Int(column), columns - 2)
        let top = min(Int(row), rows - 2)
        let acrossX = column - Double(left)
        let acrossY = row - Double(top)
        return heights.withUnsafeBytes { bytes in
            let upper = Double(bytes[top * columns + left]) * (1 - acrossX) + Double(bytes[top * columns + left + 1]) * acrossX
            let lower = Double(bytes[(top + 1) * columns + left]) * (1 - acrossX) + Double(bytes[(top + 1) * columns + left + 1]) * acrossX
            return (upper * (1 - acrossY) + lower * acrossY) / 255
        }
    }

    /// The height of the ground at a point of the canvas, in the map's own unit.
    public func height(at point: CGPoint, canvas: CGSize) -> Double {
        guard canvas.width > 0, canvas.height > 0 else { return 0 }
        return level(x: point.x / canvas.width, y: point.y / canvas.height) * relief * max(canvas.width, canvas.height)
    }

    /// The terrain of a canvas that was turned or resized: `transform` takes a point of the old canvas to the new one. The grid
    /// is read back through the inverse, so it stays a grid. `self` when the transform cannot be inverted.
    public func transformed(from oldSize: CGSize, to newSize: CGSize, by transform: (CGPoint) -> CGPoint) -> MapTerrain {
        guard isValid, oldSize.width > 0, oldSize.height > 0, newSize.width > 0, newSize.height > 0 else { return self }
        // The change of a canvas is affine (a turn and a scale), so three points describe it.
        let origin = transform(.zero)
        let alongX = transform(CGPoint(x: oldSize.width, y: 0))
        let alongY = transform(CGPoint(x: 0, y: oldSize.height))
        let forward = CGAffineTransform(
            a: (alongX.x - origin.x) / oldSize.width, b: (alongX.y - origin.y) / oldSize.width,
            c: (alongY.x - origin.x) / oldSize.height, d: (alongY.y - origin.y) / oldSize.height,
            tx: origin.x, ty: origin.y
        )
        guard abs(forward.a * forward.d - forward.b * forward.c) > 0.000_001 else { return self }
        let inverse = forward.inverted()
        // A quarter turn swaps the sides of the grid too.
        let isTurned = abs(forward.b) > abs(forward.a)
        let newColumns = isTurned ? rows : columns
        let newRows = isTurned ? columns : rows
        var newHeights = Data(count: newColumns * newRows)
        for row in 0..<newRows {
            for column in 0..<newColumns {
                let point = CGPoint(
                    x: Double(column) / Double(newColumns - 1) * newSize.width,
                    y: Double(row) / Double(newRows - 1) * newSize.height
                ).applying(inverse)
                newHeights[row * newColumns + column] = UInt8((level(x: point.x / oldSize.width, y: point.y / oldSize.height) * 255).rounded())
            }
        }
        var result = self
        result.columns = newColumns
        result.rows = newRows
        result.heights = newHeights
        // The height stays the same share of the longer side.
        result.scenery = scenery.map { item in
            let point = transform(CGPoint(x: item.x * oldSize.width, y: item.y * oldSize.height))
            var moved = item
            moved.x = point.x / newSize.width
            moved.y = point.y / newSize.height
            return moved
        }
        return result
    }

    /// The form the database keeps.
    public var storedData: Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(self)
    }

    /// `nil` for no data, and for data that is not a readable terrain.
    public init?(storedData: Data?) {
        guard let storedData, !storedData.isEmpty,
              let terrain = try? JSONDecoder().decode(MapTerrain.self, from: storedData), terrain.isValid else { return nil }
        self = terrain
        if scenery.count > Self.maximumScenery { scenery.removeLast(scenery.count - Self.maximumScenery) }
    }
}

/// A tree, rock or house on the ground of a landscape map.
public struct MapTerrainScenery: Codable, Equatable, Hashable, Sendable {
    /// Saved in the database, so never renumber a case.
    public enum Kind: Int, Sendable, CaseIterable {
        case conifer = 0
        case broadleaf = 1
        case palm = 2
        case cactus = 3
        case rock = 4
        case deadTree = 5
        case house = 6
        case snowConifer = 7
    }

    /// The raw value of a `Kind`; a kind of a newer version is not shown.
    public var kind: Int
    /// The centre, as fractions of the canvas.
    public var x: Double
    public var y: Double
    /// Half its width, as a fraction of the longer side of the canvas.
    public var radius: Double

    public init(kind: Kind, x: Double, y: Double, radius: Double) {
        self.kind = kind.rawValue
        self.x = x
        self.y = y
        self.radius = radius
    }

    private enum CodingKeys: String, CodingKey {
        case kind = "k"
        case x
        case y
        case radius = "r"
    }
}
