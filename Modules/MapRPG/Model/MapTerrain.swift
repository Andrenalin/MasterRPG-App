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
    /// The houses, walls and towers of a village or city. Optional, so that maps saved before (and versions of the app
    /// that do not know it) read the rest.
    public var buildings: [MapTerrainBuilding]?
    /// How long a meter is on the canvas, as a fraction of its longer side: sizes the windows and the textures of the buildings.
    public var meter: Double?
    /// Whether the terrain was read out of the picture of the map, so that it can be read again or taken away. Optional, so
    /// that maps saved before read the rest.
    public var isFromPicture: Bool?

    public static let maximumBuildings = 8_000

    /// The textures of the app the buildings wear.
    public var textureIds: Set<UUID> {
        var patterns: Set<Int> = []
        for building in buildings ?? [] {
            if let wall = building.wallPattern { patterns.insert(wall) }
            if let roof = building.roofPattern { patterns.insert(roof) }
        }
        return Set(patterns.compactMap { MapGeneratorFloorTexture(rawValue: $0).map(MapSystemTexture.id(of:)) })
    }

    public init(
        columns: Int, rows: Int, heights: Data, relief: Double, scenery: [MapTerrainScenery] = [], sceneryWash: Double = 0,
        buildings: [MapTerrainBuilding] = []
    ) {
        self.columns = columns
        self.rows = rows
        self.heights = heights
        self.relief = relief
        self.scenery = scenery
        self.sceneryWash = sceneryWash
        self.buildings = buildings.isEmpty ? nil : buildings
    }

    /// A package from a file or a peer may hold any number of solids; only as many as the database reads are kept.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        columns = try container.decode(Int.self, forKey: .columns)
        rows = try container.decode(Int.self, forKey: .rows)
        heights = try container.decode(Data.self, forKey: .heights)
        relief = try container.decode(Double.self, forKey: .relief)
        scenery = Array(try container.decode([MapTerrainScenery].self, forKey: .scenery).prefix(Self.maximumScenery))
        sceneryWash = try container.decode(Double.self, forKey: .sceneryWash)
        buildings = try container.decodeIfPresent([MapTerrainBuilding].self, forKey: .buildings).map { Array($0.prefix(Self.maximumBuildings)) }
        meter = try container.decodeIfPresent(Double.self, forKey: .meter)
        isFromPicture = try container.decodeIfPresent(Bool.self, forKey: .isFromPicture)
    }

    /// Level ground with buildings on it: the terrain of a village or city.
    public static func flat(
        buildings: [MapTerrainBuilding], scenery: [MapTerrainScenery] = [], sceneryWash: Double = 0, meter: Double? = nil
    ) -> MapTerrain {
        var terrain = MapTerrain(columns: 2, rows: 2, heights: Data(count: 4), relief: 0, scenery: scenery, sceneryWash: sceneryWash, buildings: buildings)
        terrain.meter = meter
        return terrain
    }

    /// What a map keeps once the terrain read out of its picture is taken away: level, empty ground. Not `nil`, which a
    /// merge with another copy of the map takes for "nothing known" and fills with the old terrain again.
    public static var removedFromPicture: MapTerrain {
        var terrain = flat(buildings: [])
        terrain.isFromPicture = true
        return terrain
    }

    /// How high the roof of the building over a point of the canvas reaches, in the map's own unit; 0 over open ground.
    public func buildingTop(at point: CGPoint, canvas: CGSize) -> Double {
        guard let buildings, canvas.width > 0, canvas.height > 0 else { return 0 }
        let longer = max(canvas.width, canvas.height)
        return buildings.reduce(0) { top, building in
            building.contains(point, canvas: canvas) ? max(top, building.top * longer) : top
        }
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
        result.buildings = buildings?.map { building in
            building.transformed(from: oldSize, to: newSize, by: transform)
        }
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
    }
}

/// One block of a house, hall, wall or tower standing on the ground, with its roof. A building is one block or several: a
/// wing, a turret, a column. Positions and lengths are fractions of the canvas, so that it keeps its place when the picture is
/// resized.
public struct MapTerrainBuilding: Codable, Equatable, Hashable, Sendable {
    /// What closes the block at the top. Saved in the database, so never renumber a case.
    public enum Roof: Int, Sendable, CaseIterable {
        case flat = 0
        /// Two slopes and a gable at each end.
        case gable = 1
        /// Slopes on all four sides.
        case hip = 2
        /// Slopes to one point: a pyramid, or a cone on a round block.
        case spire = 3
        case dome = 4
        /// One slope, rising toward the back.
        case lean = 5
    }

    /// What a block is instead of a plain one. Saved in the database, so never renumber a case; a version of the app that
    /// does not know the key draws a plain block.
    public enum Shape: Int, Sendable, CaseIterable {
        case block = 0
        /// The four sails of a windmill, standing upright: `width` across, `height` high.
        case sails = 1
        /// The three blades of a wind turbine, standing upright.
        case rotor = 2
        /// A water wheel, standing upright: `width` across, `depth` thick.
        case wheel = 3
        /// The hull of a boat, its bow toward the positive side of `width`.
        case boat = 4
    }

    /// The centre.
    public var x: Double
    public var y: Double
    /// Along and across, as fractions of the longer side.
    public var width: Double
    public var depth: Double
    /// How far the side `width` runs along is turned from the canvas' x axis, in radians. The front is the side toward
    /// negative depth.
    public var angle: Double
    /// Up to the eaves, and from there to the top of the roof, as fractions of the longer side.
    public var height: Double
    public var roof: Double
    /// How high above the ground the block starts; `nil` stands on it.
    public var base: Double?
    /// The raw value of a `Roof`.
    public var roofStyle: Int
    /// Whether the footprint is an ellipse: a tower, a column, a dome.
    public var isRound: Bool?
    /// The rows of windows on its walls; `nil` has none.
    public var floors: Int?
    /// 0xRRGGBB, where there is no texture.
    public var wallColor: Int
    public var roofColor: Int
    /// The textures of the app on its walls and its roof, by their number.
    public var wallPattern: Int?
    public var roofPattern: Int?
    /// The raw value of a `Shape`; `nil` is a plain block.
    public var shape: Int?

    public init(
        x: Double, y: Double, width: Double, depth: Double, angle: Double, height: Double, roof: Double, wallColor: Int, roofColor: Int,
        base: Double = 0, roofStyle: Roof? = nil, isRound: Bool = false, floors: Int = 0, wallPattern: Int? = nil, roofPattern: Int? = nil,
        shape: Shape = .block
    ) {
        self.x = x
        self.y = y
        self.width = width
        self.depth = depth
        self.angle = angle
        self.height = height
        self.roof = roof
        self.wallColor = wallColor
        self.roofColor = roofColor
        self.base = base > 0 ? base : nil
        self.roofStyle = (roofStyle ?? (roof > 0 ? .gable : .flat)).rawValue
        self.isRound = isRound ? true : nil
        self.floors = floors > 0 ? floors : nil
        self.wallPattern = wallPattern
        self.roofPattern = roofPattern
        self.shape = shape == .block ? nil : shape.rawValue
    }

    private enum CodingKeys: String, CodingKey {
        case x
        case y
        case width = "w"
        case depth = "d"
        case angle = "a"
        case height = "h"
        case roof = "r"
        case base = "b"
        case roofStyle = "s"
        case isRound = "o"
        case floors = "n"
        case wallColor = "c"
        case roofColor = "t"
        case wallPattern = "u"
        case roofPattern = "v"
        case shape = "k"
    }

    /// The ids of the textures, as the table's picture store knows the textures of the app.
    public var wallTextureId: UUID? { wallPattern.flatMap(MapGeneratorFloorTexture.init(rawValue:)).map(MapSystemTexture.id(of:)) }
    public var roofTextureId: UUID? { roofPattern.flatMap(MapGeneratorFloorTexture.init(rawValue:)).map(MapSystemTexture.id(of:)) }

    /// How high its top reaches above the ground, as a fraction of the longer side.
    public var top: Double { (base ?? 0) + height + roof }

    /// The four corners of its footprint on a canvas.
    public func footprint(canvas: CGSize) -> [CGPoint] {
        let longer = max(canvas.width, canvas.height)
        let center = CGPoint(x: x * canvas.width, y: y * canvas.height)
        let along = CGPoint(x: cos(angle) * width * longer / 2, y: sin(angle) * width * longer / 2)
        let across = CGPoint(x: -sin(angle) * depth * longer / 2, y: cos(angle) * depth * longer / 2)
        return [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)].map { a, b in
            CGPoint(x: center.x + along.x * a + across.x * b, y: center.y + along.y * a + across.y * b)
        }
    }

    public func contains(_ point: CGPoint, canvas: CGSize) -> Bool {
        let longer = max(canvas.width, canvas.height)
        let dx = point.x - x * canvas.width
        let dy = point.y - y * canvas.height
        // Nearly every building of a town is nowhere near the point: that takes no trigonometry to see, and a drag over
        // the town asks this of all of them many times.
        let reach = (abs(width) + abs(depth)) * longer / 2
        guard abs(dx) <= reach, abs(dy) <= reach else { return false }
        let along = dx * cos(angle) + dy * sin(angle)
        let across = -dx * sin(angle) + dy * cos(angle)
        return abs(along) <= width * longer / 2 && abs(across) <= depth * longer / 2
    }

    /// The building on a canvas that was turned or resized.
    func transformed(from oldSize: CGSize, to newSize: CGSize, by transform: (CGPoint) -> CGPoint) -> MapTerrainBuilding {
        let oldLonger = max(oldSize.width, oldSize.height)
        let newLonger = max(newSize.width, newSize.height)
        let center = CGPoint(x: x * oldSize.width, y: y * oldSize.height)
        let movedCenter = transform(center)
        let alongEnd = transform(CGPoint(x: center.x + cos(angle) * width * oldLonger, y: center.y + sin(angle) * width * oldLonger))
        let acrossEnd = transform(CGPoint(x: center.x - sin(angle) * depth * oldLonger, y: center.y + cos(angle) * depth * oldLonger))
        let newWidth = hypot(alongEnd.x - movedCenter.x, alongEnd.y - movedCenter.y)
        let newDepth = hypot(acrossEnd.x - movedCenter.x, acrossEnd.y - movedCenter.y)
        let scale = width + depth > 0 ? (newWidth + newDepth) / ((width + depth) * oldLonger) : 1
        var result = self
        result.x = movedCenter.x / newSize.width
        result.y = movedCenter.y / newSize.height
        result.width = newWidth / newLonger
        result.depth = newDepth / newLonger
        result.angle = atan2(alongEnd.y - movedCenter.y, alongEnd.x - movedCenter.x)
        result.height = height * oldLonger * scale / newLonger
        result.roof = roof * oldLonger * scale / newLonger
        result.base = base.map { $0 * oldLonger * scale / newLonger }
        return result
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
        /// A village of a world or region: one house.
        case village = 8
        /// A walled city with its keep.
        case city = 9
        case ruins = 10
        case watchtower = 11
        case castle = 12
        case temple = 13
        case lair = 14
        case stoneCircle = 15
        case pyramid = 16
        case jungleTemple = 17

        /// Whether it stands for a village, city or landmark, which has a name of its own.
        public var isPlace: Bool {
            rawValue >= Kind.village.rawValue
        }

        /// How far its drawing reaches above its middle, in radiuses: the name of the place stands above that.
        public var reach: Double {
            switch self {
            case .watchtower: 1.5
            case .temple: 1.4
            case .city: 0.85
            default: 0.9
            }
        }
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
