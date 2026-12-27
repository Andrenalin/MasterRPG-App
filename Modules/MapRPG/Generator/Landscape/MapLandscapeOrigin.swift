// @copyright André Trettin

import CoreGraphics
import Foundation

/// What a landscape opened from a map starts from.
enum MapLandscapeOrigin: Sendable {
    /// A closer look at a hex: of the next scale down.
    case area(MapAreaSource)
    /// The next map of a landscape.
    case beside(MapBesideSource)

    /// Sets the answers the origin decides.
    func decide(_ settings: inout MapLandscapeSettings) {
        switch self {
        case let .area(source):
            settings.scale = source.childScale
        case let .beside(source):
            source.decide(&settings)
        }
    }

    func inheritance(for settings: MapLandscapeSettings) -> MapLandscapeInheritance {
        switch self {
        case let .area(source): source.inheritance(for: settings)
        case let .beside(source): source.inheritance
        }
    }

    /// The villages the new map takes over, which nobody has to name.
    var sharedVillages: Int {
        switch self {
        case let .area(source): source.childScale.hasSettlements ? source.villages.count : 0
        case let .beside(source): source.inheritance.settlements.count
        }
    }
}

/// A hex of a map and what runs through it, in the canvas points of that map.
struct MapAreaSource: Sendable {
    /// The share of the hex that lies under water.
    var waterShare: Double
    var middle: CGPoint
    var hexWidth: Double
    var rivers: [MapLandscapeCourse]
    var roads: [[CGPoint]]
    /// The scale of the map the hex opens into.
    var childScale = MapLandscapeScale.battlefield
    /// The settlement lying on the hex, if any.
    var villages: [MapLandscapeSettlement] = []
    /// The name of the map the hex belongs to.
    var parentName = ""

    /// - Parameters:
    ///   - courses: the rivers of the region; only those through the hex are kept.
    ///   - water: one bit per sample of `terrain`; `nil` takes the lowest ground for water.
    init(
        terrain: MapTerrain?, water: Data?, canvas: CGSize, middle: CGPoint, hexWidth: Double,
        courses: [MapLandscapeCourse] = [], roads: [[CGPoint]] = []
    ) {
        self.middle = middle
        self.hexWidth = hexWidth
        let reach = hexWidth * 0.55
        func passes(_ points: [CGPoint]) -> Bool {
            zip(points, points.dropFirst()).contains { Self.distance(of: middle, from: $0.0, to: $0.1) <= reach }
        }
        rivers = courses.filter { $0.kind != .lava && passes($0.points) }
        self.roads = roads.filter(passes)
        waterShare = terrain.map { Self.measuredWater(in: $0, water: water, canvas: canvas, middle: middle, radius: hexWidth / 2) } ?? 0
    }

    private static func distance(of point: CGPoint, from start: CGPoint, to end: CGPoint) -> Double {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = dx * dx + dy * dy
        let along = length > 0 ? min(max(((point.x - start.x) * dx + (point.y - start.y) * dy) / length, 0), 1) : 0
        return hypot(point.x - start.x - dx * along, point.y - start.y - dy * along)
    }

    private static func measuredWater(in terrain: MapTerrain, water: Data?, canvas: CGSize, middle: CGPoint, radius: Double) -> Double {
        guard terrain.isValid, canvas.width > 0, canvas.height > 0 else { return 0 }
        var samples = 0
        var wet = 0
        for row in 0..<terrain.rows {
            let y = Double(row) / Double(terrain.rows - 1) * canvas.height
            guard abs(y - middle.y) <= radius else { continue }
            for column in 0..<terrain.columns {
                let x = Double(column) / Double(terrain.columns - 1) * canvas.width
                guard hypot(x - middle.x, y - middle.y) <= radius else { continue }
                samples += 1
                let index = row * terrain.columns + column
                if let water {
                    if index / 8 < water.count, water[water.startIndex + index / 8] & (1 << (index % 8)) != 0 { wet += 1 }
                } else if terrain.heights[terrain.heights.startIndex + index] == 0 {
                    wet += 1
                }
            }
        }
        // Some dry ground is left to stand on.
        return samples > 0 ? min(Double(wet) / Double(samples), 0.85) : 0
    }

    /// The hex spread over the whole battlefield: its river and road run the same way.
    func inheritance(for settings: MapLandscapeSettings) -> MapLandscapeInheritance {
        var result = MapLandscapeInheritance()
        result.waterShare = waterShare
        result.isDetail = true
        // A region has places of its own besides the city of the hex; the country around a place has only what was on the hex.
        result.addsOwnSettlements = childScale == .region
        let canvas = settings.canvasSize
        let scale = max(canvas.width, canvas.height) / max(hexWidth, 1)
        func placed(_ point: CGPoint) -> CGPoint {
            CGPoint(x: canvas.width / 2 + (point.x - middle.x) * scale, y: canvas.height / 2 + (point.y - middle.y) * scale)
        }
        /// The runs of a line on the battlefield, with points close enough together to be drawn smoothly; each point comes
        /// with the index of the piece it lies on.
        func runs(of points: [CGPoint]) -> [[(point: CGPoint, piece: Int)]] {
            var dense: [(point: CGPoint, piece: Int)] = []
            for (index, pair) in zip(points, points.dropFirst()).enumerated() {
                guard Self.distance(of: middle, from: pair.0, to: pair.1) <= hexWidth else { continue }
                let start = placed(pair.0)
                let end = placed(pair.1)
                let steps = max(1, Int((hypot(end.x - start.x, end.y - start.y) / 8).rounded(.up)))
                for step in 0..<steps {
                    let share = Double(step) / Double(steps)
                    dense.append((CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share), index))
                }
            }
            let line = dense.map(\.point)
            return MapLandscapeBuilder.runs(of: line, inside: CGRect(origin: .zero, size: canvas))
                .filter { $0.count >= 2 }
                .map { $0.map { dense[$0] } }
        }
        // How much wider a river of the parent map is drawn on this one.
        let battlefield = settings.scale == .battlefield
        let widening = battlefield ? 6.0 : 2.5
        if settings.hasRivers, !rivers.isEmpty {
            let widest = MapLandscapeSettings.hexWidth * (battlefield ? 1.2 : 0.5)
            result.courses = rivers.flatMap { river in
                runs(of: river.points).map { run in
                    MapLandscapeCourse(
                        kind: river.kind, points: run.map(\.point),
                        widths: run.map { item in
                            let width = item.piece < river.widths.count ? river.widths[item.piece] : (river.widths.last ?? 0)
                            return min(max(width * widening, MapLandscapeSettings.hexWidth * (battlefield ? 0.3 : 0.1)), widest)
                        }
                    )
                }
            }
        }
        if settings.hasRoads, !roads.isEmpty {
            result.roads = roads.flatMap { runs(of: $0).map { $0.map(\.point) } }
        }
        if childScale.hasSettlements {
            // Kept off the very edge, where its houses would be cut.
            let margin = MapLandscapeSettings.hexWidth * 2
            result.detailSettlements = villages.map { village in
                let point = placed(village.center)
                return MapLandscapeSettlement(
                    center: CGPoint(
                        x: min(max(point.x, margin), canvas.width - margin), y: min(max(point.y, margin), canvas.height - margin)
                    ),
                    isTown: village.isTown, landmark: village.landmark
                )
            }
        }
        return result
    }
}

/// The maps around the next map of a landscape.
struct MapBesideSource: Sendable {
    var inheritance: MapLandscapeInheritance
    /// The answers the new map has to share; all but the name when the landscape kept them.
    var settings: MapLandscapeSettings
    /// Whether the landscape kept its answers; an older one only says how large it is.
    var keepsAnswers: Bool

    func decide(_ settings: inout MapLandscapeSettings) {
        if keepsAnswers {
            // The name and whether the hex lines are painted stay the game master's to choose.
            let asked = settings
            settings = self.settings
            settings.name = asked.name
            settings.hidesGrid = asked.hidesGrid
        } else {
            settings.scale = self.settings.scale
            settings.size = self.settings.size
        }
    }
}
